module Empire
  # Raised when the login handshake does not reach the playing phase.
  class LoginError < StandardError; end

  # Raised when input is not something this client is willing to send.
  class RefusedInput < StandardError; end

  # One logged-in Empire session: the login handshake, then the state machine
  # that tracks whether the server is waiting for a command, waiting for an
  # argument, or busy.
  #
  # Output is delivered to a handler rather than returned, because a session
  # receives messages nobody asked for — a telegram arriving, a country being
  # attacked — at any moment. See Session::Handler for the contract.
  #
  # This class is deliberately synchronous and owns no threads: #poll reads
  # exactly one line and returns. A caller that wants a long-lived session runs
  # #poll in a loop on its own thread.
  class Session
    # What a caller must implement to receive output. Subclass it, or duck-type
    # the four methods.
    class Handler
      # One command's worth of output, delivered when the server next prompts.
      # `prompt` is {type: :command, minutes:, btus:} or {type: :argument, text:}.
      def batch(lines:, prompt:); end

      # An asynchronous message: a telegram, an attack, an announcement.
      def flash(text:); end

      # The count of unread telegrams changed.
      def inform(text:); end

      # The server is ending the session.
      def closed(text:); end

      # Something the server asked for that this client will not do.
      def refused(reason:, detail:); end
    end

    # Redirection characters. `doc/clients-howto` says the server recognises
    # redirection only on command lines, never on argument lines, so screening
    # command lines is both sufficient and unambiguous.
    #
    # C_REDIR asks the client to write the command's output to a file and
    # C_PIPE asks it to run a shell command. Neither is something a web client
    # should ever do, so the safe move is to never let the server ask.
    REDIRECTION = /[>|]/

    # Control characters are not allowed in input, except tab.
    FORBIDDEN_IN_INPUT = /[\x00-\x08\x0a-\x1f\x7f]/

    attr_reader :phase, :awaiting, :prompt, :greeting

    # `batch_files` maps the text the gateway expects a C_EXECUTE to name onto
    # a path this process may read. Anything not in it is refused. It is empty
    # by default, so a session refuses every C_EXECUTE until someone opts in.
    def initialize(connection:, country:, password:, handler:,
                   client_id: "empgw/0.1", batch_files: {})
      @connection = connection
      @country = country
      @password = password
      @handler = handler
      @client_id = client_id
      @batch_files = batch_files

      @phase = :connecting
      @awaiting = nil
      @prompt = nil
      @batch = []
    end

    # Run the login handshake, ending at the start of the playing phase. The
    # first command prompt arrives afterwards, through #poll like anything else.
    def login
      raise LoginError, "login has already run" unless @phase == :connecting

      @greeting = expect_login_prompt
      @phase = :login

      login_command("client #{@client_id}", describe: "client identification")
      # This must precede `play`. Until UTF-8 is negotiated the session is
      # ASCII, where the high bit of a text byte means highlighting rather than
      # text, and the byte stream is not valid UTF-8.
      login_command("options utf-8", describe: "UTF-8 negotiation")
      login_command("coun #{@country}", describe: "country name")
      # The password is never interpolated into an error message. On a bad
      # password the server replies "password bad, logging entry" and writes
      # the attempted password to its own log, so that log is a secret too.
      login_command("pass #{@password}", describe: "password")

      start_playing
      @greeting
    end

    # Read exactly one line of output and act on it. Returns true while the
    # session is alive, false once the server has closed its end.
    def poll
      line = @connection.read_line
      if line.nil?
        @phase = :closed
        return false
      end

      dispatch(line)
      true
    end

    # Send one line of player input. Which kind of line it is depends on which
    # prompt is outstanding: at a command prompt it is an Empire command, at an
    # argument prompt it is an answer to the question the command asked.
    def send_line(text)
      raise RefusedInput, "not in the playing phase" unless @phase == :playing

      line = text.to_s
      raise RefusedInput, "input must be a single line" if line.include?("\n")
      raise RefusedInput, "input contains control characters" if line.match?(FORBIDDEN_IN_INPUT)

      if @awaiting == :command && line.match?(REDIRECTION)
        raise RefusedInput, "redirection is not available in this client"
      end

      @awaiting = nil
      @connection.write_line(line)
    end

    # "ctld" is the wire word for end of input. At a command prompt it ends the
    # session; at an argument prompt it aborts the running command; inside a
    # batch file it marks the end of the file.
    def signal_eof
      @connection.write_line("ctld")
    end

    # "aborted" is the wire word for an interrupt, the equivalent of Ctrl-C.
    # It cancels the command in progress.
    def signal_interrupt
      @connection.write_line("aborted")
    end

    def close
      @connection.close
      @phase = :closed
    end

    private

    def dispatch(line)
      case line.kind
      when :prompt
        @prompt = Protocol.parse_prompt(line.text)
        @awaiting = :command
        deliver_batch(command_prompt)
      when :flush
        @awaiting = :argument
        deliver_batch({ type: :argument, text: Protocol.plain_text(line.text) })
      when :flash
        @handler.flash(text: Protocol.plain_text(line.text))
      when :inform
        @handler.inform(text: Protocol.plain_text(line.text))
      when :exit
        @phase = :closed
        @handler.closed(text: Protocol.plain_text(line.text))
      when :execute
        handle_execute(line.text)
      when :redir, :pipe
        refuse_redirection(line)
      else
        # C_DATA, and any ID this client does not know: `doc/clients-howto`
        # says to treat those as ordinary output.
        @batch << line
      end
    end

    def command_prompt
      { type: :command, minutes: @prompt&.minutes, btus: @prompt&.btus }
    end

    def deliver_batch(prompt_description)
      lines = @batch.map do |line|
        { kind: line.kind, runs: Protocol.decode_text(line.text) }
      end
      @batch = []
      @handler.batch(lines: lines, prompt: prompt_description)
    end

    # C_EXECUTE asks this process to read a file and stream it back, ending
    # with "ctld". The file is read here, on the client side, so the path the
    # server names is meaningless unless we put it there ourselves — which is
    # why only paths registered in `batch_files` are honoured.
    def handle_execute(text)
      name = text.to_s.split(" ").first
      path = @batch_files[name]

      unless path
        @handler.refused(reason: :execute, detail: name.to_s)
        # Interrupt rather than send an empty file: the server would otherwise
        # treat "ctld" as a complete, empty batch and carry on as if it worked.
        return signal_interrupt
      end

      File.foreach(path) { |file_line| @connection.write_line(file_line.chomp) }
      signal_eof
    end

    def refuse_redirection(line)
      @handler.refused(reason: line.kind, detail: line.text)
      signal_interrupt
    end

    def expect_login_prompt
      line = read_until(%i[init exit])
      raise LoginError, "server did not open with a login prompt" unless line&.kind == :init

      line.text
    end

    def login_command(line, describe:)
      @connection.write_line(line)
      reply = read_until(%i[cmdok cmderr badcmd exit])

      raise LoginError, "server closed the connection during #{describe}" if reply.nil?
      return if reply.kind == :cmdok

      raise LoginError, "#{describe} rejected: #{Protocol.plain_text(reply.text)}"
    end

    def start_playing
      @connection.write_line("play")
      reply = read_until(%i[init cmderr badcmd exit])

      raise LoginError, "server closed the connection during play" if reply.nil?
      unless reply.kind == :init
        raise LoginError, "play refused: #{Protocol.plain_text(reply.text)}"
      end
      unless reply.text == Protocol::VERSION
        raise LoginError, "server speaks protocol version #{reply.text.inspect}, not #{Protocol::VERSION}"
      end

      @phase = :playing
    end

    # Read until one of `kinds` arrives, keeping any output seen on the way.
    # Returns nil if the server closes its end first.
    def read_until(kinds)
      loop do
        line = @connection.read_line
        return nil if line.nil?
        return line if kinds.include?(line.kind)

        @batch << line
      end
    end
  end
end
