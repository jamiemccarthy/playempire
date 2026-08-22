module Empire
  # A line-by-line record of one session's conversation with the Empire
  # server. Off unless EMPIRE_TRACE is set — see bin/gateway.
  #
  # This is the reason `keep_journal` stays 0 on every server. Empire's own
  # journal writes every input line verbatim, before parsing (journal_input,
  # src/lib/player/login.c:101), so it records `pass <password>` for every
  # login of every country. A trace here can tell which lines carry a secret
  # and which do not, because the gateway is what composed them.
  #
  # Two things keep a password out:
  #
  #   - every outgoing line goes through `redact` first
  #   - while a password-bearing command is in flight, Session traces neither
  #     direction and asks for a `withheld` marker instead
  class Trace
    # `redact` takes an outgoing line and returns what may be shown of it.
    # It is passed in rather than reached for, so that the rules about which
    # commands carry passwords stay in one file — see Empire::Interceptions.
    def initialize(logger:, label:, redact:)
      @logger = logger
      @label = label
      @redact = redact
    end

    def sent(text)
      write(">", @redact.call(text))
    end

    def received(line)
      write("<", "#{line.kind} #{line.text}")
    end

    def withheld(count, reason)
      write("-", "#{count} #{count == 1 ? 'line' : 'lines'} withheld (#{reason})")
    end

    private

    # Control characters would break up the log; highlighting arrives as shift
    # out and shift in and is invisible rather than harmless.
    def write(direction, text)
      @logger&.info("trace #{@label} #{direction} #{text.to_s.gsub(/[\x00-\x1f\x7f]/, "·")}")
    end
  end
end
