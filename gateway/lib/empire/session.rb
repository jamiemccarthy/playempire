module Empire
  # Raised when the login handshake does not reach the playing phase.
  class LoginError < StandardError; end

  # Raised when input is not something this client is willing to send.
  class RefusedInput < StandardError; end

  # Raised when a synchronous exchange ran out of time waiting for its batch.
  class CommandTimeout < StandardError; end

  # Raised when a synchronous exchange cannot start because the session is at
  # an argument prompt: a command the player is already running has asked them
  # a question, and only their answer clears it.
  class AwaitingAnswer < StandardError; end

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
      #
      # `journal`, when present, is the record of the command that produced this
      # batch: {sequence:, command:, issued_at: , intercepted: true?}. It rides
      # the terminal command-prompt batch only, so a handler can report it as a
      # command-by-command history. Nil for every argument-prompt (partial)
      # batch and for process-internal commands.
      def batch(lines:, prompt:, journal: nil); end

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

    # C_REDIR asks the client to write the command's output to a file and
    # C_PIPE asks it to run a shell command. Neither is something a web client
    # should ever do, so the safe move is to never let the server ask.
    #
    # The server recognises redirection only on command lines, never on
    # argument lines (`doc/clients-howto`), and only where a word starts with
    # `>` or `|` outside double quotes (`parse()`, src/lib/gen/parse.c). So
    # `census * > file` is redirection, and `resource * ?min>50` is a
    # condition. A word starts after whitespace that isn't inside quotes;
    # whitespace inside quotes continues the word. Should this ever disagree
    # with the server, its C_REDIR or C_PIPE is still refused with an
    # interrupt (#refuse_redirection).
    def self.redirection?(line)
      quoted = false
      word_start = true
      line.each_char do |char|
        if !quoted && char.match?(/\s/)
          word_start = true
          next
        end
        return true if word_start && (char == ">" || char == "|")

        word_start = false
        quoted = !quoted if char == '"'
      end
      false
    end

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
      @cv = ConditionVariable.new
      @phase = :connecting
      @awaiting = nil
      @prompt = nil
      # What the page needs to say what is going on at an argument prompt: the
      # first word of the command line that is running (only the first word,
      # since the rest of a line can carry a password), and the question it
      # asked last. Both are cleared at the next command prompt.
      @running_command = nil
      @question = nil
      @batch = []
      @discard_reason = nil
      @waiting = nil
      # Set by #hang_up when this side ends the session for a reason the
      # player should hear in place of the server's own goodbye.
      @hang_up_notice = nil

      # The pending journal record for the command in flight (set when the line
      # is written, settled against its output batch at the command prompt), and
      # the running sequence number for this session's commands. The sequence is
      # in-memory and starts at 0, so whoever opens the session says where the
      # country's stored journal ends (#continue_journal_after); otherwise a
      # gateway restart would reuse numbers Rails already holds, and Rails
      # drops a record whose (game, country, sequence) it has as a duplicate.
      # Rails treats the sequence as increasing, not gapless.
      @pending_journal = nil
      @journal_seq = 0
    end

    # Numbers the next journaled command after `sequence`, the highest this
    # country's journal already holds. Never lowers the count, so a caller
    # that read the journal before this session's latest record landed
    # changes nothing.
    def continue_journal_after(sequence)
      @mutex.synchronize { @journal_seq = sequence if sequence > @journal_seq }
    end

    def awaiting = @mutex.synchronize { @awaiting }
    def prompt = @mutex.synchronize { @prompt }
    def running_command = @mutex.synchronize { @running_command }
    def question = @mutex.synchronize { @question }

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
      # Quoted so a name with a space arrives as one argument: Empire's parse()
      # (src/lib/gen/parse.c) strips the quotes. A name holding a quote of its
      # own could break out of them, so it never reaches the server.
      raise LoginError, "country name contains a double quote" if @country.to_s.include?('"')

      login_command(%(coun "#{@country}"), describe: "country name")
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
    #
    # `wait_timeout` bounds how long this waits its turn — see
    # #wait_for_prompt — before giving up. It is deliberately short: this is
    # "how long to wait for the connection to free up," not "how long the
    # command itself may take to run," which the caller finds out later,
    # through the handler or #run's own `timeout`.
    #
    # `expect` is the prompt the caller judged the line against, as
    # {"awaiting" => "command"} or {"awaiting" => "argument", "question" =>
    # "Name? "}. Rails moderates and rate-limits a line by the prompt it last
    # saw, and the prompt can change before the line is written here: a
    # question can arrive first, or another tab's line can go ahead of it. If
    # the prompt it is written at differs, the line is refused rather than
    # sent as something it wasn't checked as.
    def send_line(text, silent: false, wait_timeout: 5, expect: nil)
      line = validate_line(text)
      @mutex.synchronize { send_when_ready(line, silent: silent, wait_timeout: wait_timeout, expect: expect) }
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
    #
    # `timeout` bounds the wait for the reply, once the line is sent — the
    # existing behaviour. `wait_timeout` bounds waiting for a turn beforehand
    # (see #send_line), so a second caller — this session allows only one
    # command in flight — waits for the first to finish rather than being
    # refused outright.
    def run(text, timeout: 30, wait_timeout: 5)
      line = validate_line(text)
      queue = Queue.new
      @mutex.synchronize do
        raise RefusedInput, "not in the playing phase" unless @phase == :playing

        wait_for_free_slot(wait_timeout)
        # Only claim @waiting once the server is actually ready to take this
        # line — see #write_ready_line's comment. Claiming any earlier would
        # let a reply that belongs to whatever this waited behind land in
        # this queue instead of the handler.
        #
        # `require: :command`: an *argument* prompt is somebody else's
        # question — most likely the player's own command, still waiting for
        # them to answer at the terminal — and #run has no business treating
        # it as an invitation to send an unrelated line. Sending "xdump sect
        # *" as the answer to, say, `designate`'s "desig? " doesn't fail
        # loudly; the server just accepts it as a (nonsense) designation type
        # and hands back its own "Usage: ..." error, which #run would then
        # try to read as this command's reply. Waiting for a genuine command
        # prompt is what stops that misrouting.
        wait_for_prompt(wait_timeout, require: :command)
        @waiting = queue
        write_ready_line(line)
      end

      begin
        batch = queue.pop(timeout: timeout)
        raise CommandTimeout, "no reply within #{timeout}s" if batch.nil?

        batch
      ensure
        @mutex.synchronize do
          @waiting = nil
          @cv.broadcast
        end
      end
    end

    # "ctld" is the wire word for end of input. At a command prompt it ends the
    # session; at an argument prompt it aborts the running command; inside a
    # batch file it marks the end of the file.
    def signal_eof
      write("ctld")
    end

    # Ends the session from this side. With a notice, #close posts the notice
    # as the session's last word, and the server's own goodbye ("so long...")
    # is dropped: it says nothing about why, and it may not even arrive before
    # the socket closes.
    def hang_up(notice: nil)
      @mutex.synchronize { @hang_up_notice = notice }
      signal_eof
    end

    # "aborted" is the wire word for an interrupt, the equivalent of Ctrl-C.
    # It cancels the command in progress.
    def signal_interrupt
      write("aborted")
    end

    def close
      # Marked closed before the socket goes, so the reading thread can tell a
      # deliberate shutdown from a connection that failed under it.
      # Broadcasting wakes any #run or #send_line call still waiting its turn.
      notice = @mutex.synchronize do
        @phase = :closed
        @cv.broadcast
        @hang_up_notice
      end
      @connection.close
      @handler.closed(text: notice) if notice
    end

    private

    def validate_line(text)
      line = text.to_s
      raise RefusedInput, "input must be a single line" if line.include?("\n")
      raise RefusedInput, "input contains control characters" if line.match?(FORBIDDEN_IN_INPUT)

      line
    end

    # Must be called with @mutex held. Waits until the server is actually
    # ready for a new line (see #wait_for_prompt), then sends it.
    #
    # #run cannot use this directly: it needs to claim @waiting in between
    # the wait and the send, atomically, so that a reply belonging to
    # whatever this waited behind can never be routed to #run's own queue.
    # (@waiting has to exist before the line goes out — deliver_batch has
    # nothing else that would tell it whose reply just arrived.) So #run
    # calls #wait_for_prompt and #write_ready_line itself, with its own
    # #wait_for_free_slot and the @waiting assignment sandwiched between —
    # this method is #send_line's shape of the same two steps.
    #
    # No `require: :command` here, unlike #run: a command the player is
    # already running can leave the session waiting on an *argument* prompt
    # (`designate`'s "desig? ", `read`'s telegram number, ...), and the very
    # next thing the player types is the answer to that, not a fresh
    # command. #send_line is the single live terminal for this session, so
    # there is never a question mid-flight that belongs to somebody else.
    def send_when_ready(line, silent: false, wait_timeout:, expect: nil)
      raise RefusedInput, "not in the playing phase" unless @phase == :playing

      wait_for_prompt(wait_timeout)
      refuse_unexpected_prompt(expect) if expect
      write_ready_line(line, silent: silent, journal: true)
    end

    # Must be called with @mutex held, after #wait_for_prompt.
    def refuse_unexpected_prompt(expect)
      awaiting = expect["awaiting"].to_s
      matches = awaiting == @awaiting.to_s &&
        (awaiting != "argument" || expect["question"].to_s == @question.to_s)
      return if matches

      raise RefusedInput, "The server's prompt changed before that line reached it. Send it again."
    end

    # Must be called with @mutex held, immediately after #wait_for_prompt
    # confirmed the server is ready — with the mutex held continuously
    # across both, nothing else can have changed @awaiting in between.
    def write_ready_line(line, silent: false, journal: false)
      if @awaiting == :command
        raise RefusedInput, "redirection is not available in this client" if Session.redirection?(line)

        interception = interception_for(line)
        return answer_locally(interception, line, journal: journal) if interception

        @running_command = line.split(" ").first&.downcase

        @trace&.sent(line)
        # A silenced command's batch is dropped for the same reason a
        # keepalive's is: nobody may see it. The difference is only in why.
        #
        # Set only here, where a command begins. A command that asks a
        # question is still running while it is answered, so the reason has
        # to outlive the answer -- `edit c <n> r` with no value asks for one
        # and then prints it back.
        @discard_reason = silent ? :requested : silence_for(line)&.reason

        # Record this command for the journal. Only the live player path sets
        # `journal`; process-internal `run` reads never do. A silent command and
        # a password-bearing edit are already excluded here (`@discard_reason`
        # is non-nil), which is the same test the session uses to decide nobody
        # may see the output. The line is redacted before it is retained, and an
        # answer typed at an argument prompt never reaches this branch at all.
        if journal && @discard_reason.nil?
          @pending_journal = {
            sequence: (@journal_seq += 1),
            command: Interceptions.redact(line),
            issued_at: Time.now.utc
          }
        end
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

    # Must be called with @mutex held. Between sending a line and its prompt
    # the server is not waiting for anything, and a line sent then would be
    # read as the answer to a question it has not asked yet — so this blocks
    # until it is, rather than raising immediately. That is what lets a
    # player's own command and a second caller (the web client's map/nation
    # reads) share one session without either having to time its request
    # around the other.
    #
    # `require: :command` insists the session be at a genuine idle command
    # prompt, not merely "some prompt is outstanding" — see #run's comment on
    # why it passes this and #send_when_ready's on why it does not.
    def wait_for_prompt(wait_timeout, require: nil)
      deadline = monotonic_now + wait_timeout
      while @awaiting.nil? || (require && @awaiting != require)
        raise RefusedInput, "session closed while waiting for the server to be ready" if @phase == :closed

        # Waiting is only worth doing for a command still running, which ends
        # on its own. An argument prompt ends when the player answers it and
        # not before, so a caller that needs a command prompt is told now
        # rather than after a pointless wait.
        if require == :command && @awaiting == :argument
          raise AwaitingAnswer, "the session is waiting for an answer to the server's question"
        end

        remaining = deadline - monotonic_now
        raise CommandTimeout, "the server was still busy after #{wait_timeout}s" if remaining <= 0

        @cv.wait(@mutex, remaining)
      end
    end

    # Must be called with @mutex held. #run allows only one synchronous
    # exchange at a time per session; this waits for the one in progress to
    # finish rather than refusing a second caller outright.
    def wait_for_free_slot(wait_timeout)
      deadline = monotonic_now + wait_timeout
      while @waiting
        raise RefusedInput, "session closed while waiting for the previous command to finish" if @phase == :closed

        remaining = deadline - monotonic_now
        raise CommandTimeout, "the previous synchronous command was still running after #{wait_timeout}s" if remaining <= 0

        @cv.wait(@mutex, remaining)
      end
    end

    def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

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
        @running_command = nil
        @question = nil
        deliver_batch(command_prompt)
      when :flush
        @awaiting = :argument
        @question = Protocol.plain_text(line.text)
        deliver_batch({ type: :argument, text: @question, command: @running_command })
      when :flash
        @handler.flash(text: Protocol.plain_text(line.text))
      when :inform
        @handler.inform(text: Protocol.plain_text(line.text))
      when :exit
        @phase = :closed
        @handler.closed(text: Protocol.plain_text(line.text)) unless @hang_up_notice
      when :execute
        handle_execute(line.text)
      when :redir, :pipe
        refuse_redirection(line)
      else
        # C_DATA, and any ID this client does not know: `doc/clients-howto`
        # says to treat those as ordinary output.
        @batch << line
      end

      # Wakes any #run or #send_line call waiting on @awaiting or @phase —
      # cheap to call unconditionally even on lines that don't change either,
      # since a broadcast with nothing waiting is a no-op.
      @cv.broadcast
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
    #
    # Interceptions are never forwarded, so they never settle through
    # #deliver_batch. A player's intercepted command is still a command they
    # ran, so when this is the live player path (`journal: true`) it is
    # journaled here instead, keeping each country's sequence contiguous with
    # its forwarded commands.
    def answer_locally(interception, line, journal: false)
      lines = interception.respond.call(line).map do |text|
        { kind: :data, runs: Protocol.decode_text(text) }
      end
      batch = { lines: lines, prompt: command_prompt, discarded: nil }
      if journal
        batch[:journal] = {
          sequence: (@journal_seq += 1),
          command: Interceptions.redact(line),
          issued_at: Time.now.utc,
          intercepted: true
        }
      end
      if @waiting
        @waiting.push(batch)
      else
        @handler.batch(lines: lines, prompt: command_prompt, journal: batch[:journal])
      end
      nil
    end

    def deliver_batch(prompt_description)
      lines = @batch.map do |line|
        { kind: line.kind, runs: Protocol.decode_text(line.text) }
      end
      @batch = []

      # A silenced command's output is dropped at every prompt it reaches. At
      # an argument prompt the command is still running and asking a question,
      # so the question itself is still delivered, with no lines, for whoever
      # has to answer it: `edit c <n>` prints the whole nation record, password
      # included, before asking for a key.
      #
      # Only a command prompt ends the command and clears the reason, and it is
      # the one moment the pending journal for the command in flight settles:
      # @pending_journal is non-nil only for a journal-worthy command the live
      # player path sent, so this pairs that command with the output this batch
      # holds.
      discarded = @discard_reason
      journal = nil
      finished = prompt_description[:type] == :command
      if finished
        @discard_reason = nil
        journal = @pending_journal
        @pending_journal = nil
      end

      lines = [] if discarded
      batch = { lines: lines, prompt: prompt_description, discarded: discarded }

      return @waiting.push(batch) if @waiting
      return if discarded && finished

      @handler.batch(lines: lines, prompt: prompt_description, journal: journal)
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
