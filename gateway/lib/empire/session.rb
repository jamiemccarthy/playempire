module Empire
  # Raised when the login handshake does not reach the playing phase.
  class LoginError < StandardError; end

  # Raised when input is not something this client is willing to send.
  class RefusedInput < StandardError; end

  # Raised when a synchronous exchange ran out of time waiting for its batch.
  class CommandTimeout < StandardError; end

  # One logged-in Empire session: the login handshake, then the state machine
  # that tracks whether the server is waiting for a command, waiting for an
  # argument, or busy.
  #
  # Output is delivered to a handler rather than returned, because a session
  # receives messages nobody asked for — a telegram arriving, a country being
  # attacked — at any moment. See Session::Handler for the contract.
  #
  # The session owns no threads. #poll reads exactly one line and returns, so a
  # caller that wants a long-lived session runs #poll in a loop on a thread of
  # its own; Empire::Registry does exactly that. Reading and writing may happen
  # on different threads, so everything that touches state is behind a mutex.
  # The blocking read deliberately sits outside it.
  class Session
    # What a caller must implement to receive output. Subclass it, or duck-type
    # the five methods.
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

      # Something the server asked for that this client will not do. `text` is
      # the sentence the player sees; `reason` and `detail` are for the log.
      def refused(reason:, detail:, text:); end
    end

    # A command the gateway answers itself instead of forwarding.
    #
    # Empire matches commands by prefix, so intercepting a literal string would
    # be trivially bypassed by typing an abbreviation. `minimum_abbreviation` is
    # the shortest form that reaches the command on a 4.4.1 server — three
    # characters for "country", four for "players"; anything shorter the server
    # itself rejects as ambiguous. If a future server made a listed prefix
    # ambiguous, this would intercept a command the player could not have run,
    # which is the safe direction to be wrong in.
    Interception = Struct.new(:command, :minimum_abbreviation, :respond, keyword_init: true)

    # A command whose output carries a password, so the batch it produces is
    # thrown away here rather than returned or handed to the handler.
    #
    # Discarding beats redacting: redaction has to know the exact wording, and
    # the wording is the server's to change. `matches` is called with the
    # command line and answers whether this is one of them.
    Silence = Struct.new(:reason, :matches, keyword_init: true)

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

    attr_reader :phase, :greeting

    # `batch_files` maps the text the gateway expects a C_EXECUTE to name onto
    # a path this process may read. Anything not in it is refused. It is empty
    # by default, so a session refuses every C_EXECUTE until someone opts in.
    def initialize(connection:, country:, password:, handler:,
                   client_id: "empgw/0.1", batch_files: {}, interceptions: [],
                   silences: [], trace: nil)
      @connection = connection
      @country = country
      @password = password
      @handler = handler
      @client_id = client_id
      @batch_files = batch_files
      @interceptions = interceptions
      @silences = silences
      @trace = trace

      @mutex = Mutex.new
      @phase = :connecting
      @awaiting = nil
      @prompt = nil
      @batch = []
      @discard_reason = nil
      @waiting = nil
    end

    def awaiting = @mutex.synchronize { @awaiting }
    def prompt = @mutex.synchronize { @prompt }

    # True when the server is at a command prompt with nothing in flight, which
    # is the only moment a keepalive may be sent.
    def idle? = awaiting == :command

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
        @mutex.synchronize { @phase = :closed }
        return false
      end

      @mutex.synchronize { dispatch(line) }
      true
    end

    # Send one line of player input. Which kind of line it is depends on which
    # prompt is outstanding: at a command prompt it is an Empire command, at an
    # argument prompt it is an answer to the question the command asked.
    #
    # `silent` drops the output the line produces. It is for the keepalive,
    # which exists only to stop the server timing the session out and whose
    # output nobody asked for.
    def send_line(text, silent: false)
      line = text.to_s
      raise RefusedInput, "input must be a single line" if line.include?("\n")
      raise RefusedInput, "input contains control characters" if line.match?(FORBIDDEN_IN_INPUT)

      @mutex.synchronize do
        raise RefusedInput, "not in the playing phase" unless @phase == :playing
        # One line at a time. Between sending a command and its prompt the
        # server is not waiting for anything, and a second line sent then would
        # be read as the answer to a question it has not asked yet.
        raise RefusedInput, "the server is not waiting for input" if @awaiting.nil?

        if @awaiting == :command
          raise RefusedInput, "redirection is not available in this client" if line.match?(REDIRECTION)

          interception = interception_for(line)
          return answer_locally(interception, line) if interception

          @trace&.sent(line)
          # A silenced command's batch is dropped for the same reason a
          # keepalive's is: nobody may see it. The difference is only in why.
          #
          # Set only here, where a command begins. A command that asks a
          # question is still running while it is answered, so the reason has
          # to outlive the answer -- `edit c <n> r` with no value asks for one
          # and then prints it back.
          @discard_reason = silent ? :requested : silence_for(line)&.reason
        else
          # An answer to a question the running command asked, and a password
          # can be the answer. Where it sits in the line is the command's
          # business, not something this can recognise, so it is withheld from
          # the trace rather than redacted -- but still marked, so the trace
          # does not appear to answer a question nobody was asked.
          if @discard_reason.nil?
            @trace&.sent(line)
          else
            @trace&.withheld(1, @discard_reason)
          end
        end

        @awaiting = nil
        # Writing while holding the mutex would deadlock if the socket's send
        # buffer filled, because the reading thread needs the mutex to dispatch.
        # Empire input lines are a few dozen bytes against a buffer measured in
        # tens of kilobytes, so the write completes without blocking.
        @connection.write_line(line)
      end
    end

    # Send a line and wait for the batch it produces, handing that batch back
    # to the caller instead of to the handler.
    #
    # Setup and administration are request-and-response exchanges with nobody
    # watching, so the caller wants the answer in its own hands. A player's
    # session never uses this — output there arrives whenever the server feels
    # like sending it, which is what the handler is for.
    #
    # Returns {lines:, prompt:, discarded:}. It stops at whichever prompt
    # arrives, so a command that asks a question returns the question rather
    # than hanging.
    def run(text, timeout: 30)
      queue = Queue.new
      @mutex.synchronize do
        raise RefusedInput, "a synchronous command is already in flight" if @waiting

        @waiting = queue
      end

      begin
        send_line(text)
        batch = queue.pop(timeout: timeout)
        raise CommandTimeout, "no reply within #{timeout}s" if batch.nil?

        batch
      ensure
        @mutex.synchronize { @waiting = nil }
      end
    end

    # "ctld" is the wire word for end of input. At a command prompt it ends the
    # session; at an argument prompt it aborts the running command; inside a
    # batch file it marks the end of the file.
    def signal_eof
      write("ctld")
    end

    # "aborted" is the wire word for an interrupt, the equivalent of Ctrl-C.
    # It cancels the command in progress.
    def signal_interrupt
      write("aborted")
    end

    def close
      # Marked closed before the socket goes, so the reading thread can tell a
      # deliberate shutdown from a connection that failed under it.
      @mutex.synchronize { @phase = :closed }
      @connection.close
    end

    private

    def dispatch(line)
      # Read under the mutex, so the reason cannot be set by another thread
      # between the test and the trace. Prompts are shown either way: a
      # command prompt is a pair of numbers and an argument prompt is the
      # server's own question, so neither can carry a password, and without
      # them a trace gives no sign of where one command ended and the next
      # began. Anything else withheld is marked where it happened, so the
      # trace stays in the order the lines arrived.
      if @discard_reason.nil? || %i[prompt flush].include?(line.kind)
        @trace&.received(line)
      else
        @trace&.withheld(1, @discard_reason)
      end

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

    def interception_for(line)
      word = line.split(" ").first.to_s.downcase
      return nil if word.empty?

      @interceptions.find do |interception|
        word.length >= interception.minimum_abbreviation &&
          interception.command.start_with?(word)
      end
    end

    # Answer without touching the server, which means no prompt comes back and
    # the session stays exactly where it was: still at a command prompt.
    def answer_locally(interception, line)
      lines = interception.respond.call(line).map do |text|
        { kind: :data, runs: Protocol.decode_text(text) }
      end
      batch = { lines: lines, prompt: command_prompt, discarded: nil }
      if @waiting
        @waiting.push(batch)
      else
        @handler.batch(lines: lines, prompt: command_prompt)
      end
      nil
    end

    def deliver_batch(prompt_description)
      lines = @batch.map do |line|
        { kind: line.kind, runs: Protocol.decode_text(line.text) }
      end
      @batch = []

      # An argument prompt means the command is still running and is asking a
      # question, so its output so far still has to reach whoever is waiting.
      # Only a command prompt ends the batch and clears the reason.
      discarded = @discard_reason
      if prompt_description[:type] == :command
        @discard_reason = nil
      else
        discarded = nil
      end

      lines = [] if discarded
      batch = { lines: lines, prompt: prompt_description, discarded: discarded }

      return @waiting.push(batch) if @waiting

      @handler.batch(lines: lines, prompt: prompt_description) unless discarded
    end

    # Every line this session sends, other than a batch file's contents and
    # the answers described in #send_line, goes through here so the trace sees
    # exactly what went out.
    def write(line)
      @trace&.sent(line)
      @connection.write_line(line)
    end

    # The first silence rule that claims this command line, or nil.
    def silence_for(line)
      @silences.find { |silence| silence.matches.call(line) }
    end

    # C_EXECUTE asks this process to read a file and stream it back, ending
    # with "ctld". The file is read here, on the client side, so the path the
    # server names is meaningless unless we put it there ourselves — which is
    # why only paths registered in `batch_files` are honoured.
    def handle_execute(text)
      name = text.to_s.split(" ").first
      path = @batch_files[name]

      unless path
        @handler.refused(reason: :execute, detail: name.to_s,
                         text: "Batch files are not available in this client.")
        # Interrupt rather than send an empty file: the server would otherwise
        # treat "ctld" as a complete, empty batch and carry on as if it worked.
        return signal_interrupt
      end

      sent = 0
      File.foreach(path) do |file_line|
        @connection.write_line(file_line.chomp)
        sent += 1
      end
      # Contents are not traced. A batch file is exactly the shape of thing
      # that holds `add` lines, and this streams it a line at a time rather
      # than composing it, so there is nothing here that knows what is in it.
      @trace&.withheld(sent, "batch file #{name}")
      signal_eof
    end

    def refuse_redirection(line)
      @handler.refused(reason: line.kind, detail: line.text,
                       text: "Redirecting output is not available in this client.")
      signal_interrupt
    end

    def expect_login_prompt
      line = read_until(%i[init exit])
      raise LoginError, "server did not open with a login prompt" unless line&.kind == :init

      line.text
    end

    def login_command(line, describe:)
      write(line)
      reply = read_until(%i[cmdok cmderr badcmd exit])

      raise LoginError, "server closed the connection during #{describe}" if reply.nil?
      return if reply.kind == :cmdok

      raise LoginError, "#{describe} rejected: #{Protocol.plain_text(reply.text)}"
    end

    def start_playing
      write("play")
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

        # Login runs before any command, so no reason can be standing here.
        @trace&.received(line)
        return line if kinds.include?(line.kind)

        @batch << line
      end
    end
  end
end
