module Empire
  # What the gateway does to a command line before it reaches the server, and
  # to the output that comes back.
  #
  # Two rules live here. An interception answers a command the gateway will not
  # forward; a silence forwards the command but throws its output away.
  #
  # Empire matches commands by prefix, so each entry carries the shortest form
  # a 4.4.1 server resolves to that command. Anything shorter the server itself
  # calls ambiguous, so nothing slips past by being abbreviated. The gateway
  # can't load lib/, so the numbers are written here, and
  # spec/gateway/interceptions_spec.rb checks each one against
  # EmpireCommands::PrefixResolver, the one prefix rule (D-53). If a future
  # server made one of these prefixes ambiguous this would intercept a command
  # the player could not have run, which is the safe direction to be wrong in.
  module Interceptions
    # `players` and `country` report who is connected. Holding sessions open
    # makes both of them lie: every player looks permanently online, never
    # idle, with an absurd total time.
    PRESENCE = [
      Session::Interception.new(
        command: "players", minimum_abbreviation: 4,
        respond: ->(_line) { [ "Who is online is shown in the web client, not here." ] }
      ),
      Session::Interception.new(
        command: "country", minimum_abbreviation: 3,
        respond: ->(_line) { [ "Country status is shown in the web client, not here." ] }
      )
    ].freeze

    # `change` rewrites either the country name or the representative field,
    # and the gateway depends on both. It logs in by name, because `coun`
    # resolves a country with an exact strcmp against it (natbyname,
    # src/lib/player/nat.c:39) and has no path that takes a number, and it
    # authenticates with the representative. A player running `change` would
    # lock their own country out of the web client entirely.
    IDENTITY = [
      Session::Interception.new(
        command: "change", minimum_abbreviation: 2,
        respond: lambda { |_line|
          [ "Your country name and password are managed by the web client.",
            "Changing them here would lock this country out of it." ]
        }
      )
    ].freeze

    # The commands that read the server's help files.
    #
    # `info` and `help` are the same command in Empire (both call c_info).
    # The web client has its own manual at /manual, so these are intercepted
    # rather than forwarded. The help pane on the play screen shows the
    # manual page for the topic as the player types it; the interception
    # answer is what the transcript shows when they press Enter.
    INFO = [
      Session::Interception.new(
        command: "info", minimum_abbreviation: 2,
        respond: lambda { |line|
          topic = line.split(/\s+/, 2)[1]&.strip
          if topic.to_s.empty?
            [ "Type a topic name after info, e.g. 'info move'." ]
          else
            [ "Manual page for #{topic} is shown in the help pane." ]
          end
        }
      ),
      Session::Interception.new(
        command: "help", minimum_abbreviation: 3,
        respond: lambda { |line|
          topic = line.split(/\s+/, 2)[1]&.strip
          if topic.to_s.empty?
            [ "Type a topic name after help, e.g. 'help move'." ]
          else
            [ "Manual page for #{topic} is shown in the help pane." ]
          end
        }
      ),
      # `apropos` searches the server's own help files, which are not the
      # manual this site shows: they still list the ship type the game leaves
      # out (D-84).
      Session::Interception.new(
        command: "apropos", minimum_abbreviation: 2,
        respond: ->(_line) { [ "To search the manual, press Open beside Command help and use its search box." ] }
      )
    ].freeze

    # The group-one communication commands (D-40): the ways a player writes or
    # reads free-form text addressed to other players. Writing these now
    # happens in Rails, where the text is stored and can be moderated; the
    # interceptions answer with where the capability went, the same way
    # `players` and `country` are answered today. A command that would have
    # sent something says first that it wasn't sent. `declare` and `consider`
    # are deliberately absent — they are gameplay that sets relations, not
    # free-form text, and are handled separately (D-40). So is `read`: with
    # `telegram` caught here, Empire's mailbox holds only the notices Empire
    # writes itself, and `read` is how a player sees them.
    COMMUNICATION = [
      Session::Interception.new(
        command: "telegram", minimum_abbreviation: 3,
        respond: ->(_line) { [ "Not sent. Messages to other countries are sent and read in the Messages pane." ] }
      ),
      Session::Interception.new(
        command: "announce", minimum_abbreviation: 3,
        respond: ->(_line) { [ "Not sent. Announcements are sent and read in the Messages pane." ] }
      ),
      Session::Interception.new(
        command: "flash", minimum_abbreviation: 3,
        respond: ->(_line) { [ "Not sent. Flashes aren't available; send a message from the Messages pane instead." ] }
      ),
      Session::Interception.new(
        command: "wall", minimum_abbreviation: 2,
        respond: ->(_line) { [ "Not sent. Messages to your allies are sent and read in the Messages pane." ] }
      ),
      Session::Interception.new(
        command: "pray", minimum_abbreviation: 3,
        respond: ->(_line) { [ "Not sent. Messages to the game team can't be sent from a game yet." ] }
      ),
      Session::Interception.new(
        command: "wire", minimum_abbreviation: 3,
        respond: ->(_line) { [ "Announcements are read in the Messages pane." ] }
      )
    ].freeze

    DEFAULT = (PRESENCE + IDENTITY + INFO + COMMUNICATION).freeze

    # Deity `edit` on a country can put a password on the wire coming back.
    # With no key it prints the whole nation record, and "Representative <r>"
    # is that record's password field (src/lib/commands/edit.c:231). With the
    # `r` key it names both the old value and the new one.
    #
    # Other country edits — status, BTUs, cash — are left alone, because the
    # setup path needs to see whether they worked.
    COUNTRY_EDIT = /\A\s*ed(i(t)?)?\s+c\S*\s+(?<rest>.*)\z/i

    # One argument as Empire's parse() (src/lib/gen/parse.c) reads it: a run
    # of non-space characters, where a double quote turns quoting on or off so
    # a quoted space stays inside. A country name with a space is sent quoted.
    ARGUMENT = /(?:"[^"]*"?|[^\s"])+/

    def self.arguments(text) = text.scan(ARGUMENT)

    def self.password_bearing_edit?(line)
      match = COUNTRY_EDIT.match(line.to_s)
      return false unless match

      # `edit c <selector> [<key> <value>]...`: everything after the selector
      # alternates key, value.
      selector, *pairs = arguments(match[:rest])
      return false if selector.nil?

      pairs.empty? || pairs.each_slice(2).any? { |key, _value| key.delete('"').casecmp?("r") }
    end

    SILENCES = [
      Session::Silence.new(
        reason: :password, matches: method(:password_bearing_edit?)
      )
    ].freeze

    # What a traced line may show of itself. Three of the lines the gateway
    # sends carry a password, and each is recognisable from its own text:
    #
    #   pass <password>                       the login handshake
    #   add <number> <name> <password> p      creating a country
    #   edit c <selector> ... r <value>       setting one
    #
    # Anything else is shown as it was sent. A line whose secret is not in a
    # predictable position — an answer typed at an argument prompt, say — is
    # not redacted here, because it cannot be recognised; Session withholds
    # those instead, by not tracing at all while such a command is in flight.
    def self.redact(line)
      text = line.to_s
      return text.sub(/\A(\s*pass\s+).*\z/i, '\1<password>') if /\A\s*pass\s+/i.match?(text)
      return text.sub(/\A(\s*add\s+\d+\s+#{ARGUMENT}\s+)\S+/i, '\1<password>') if /\A\s*add\s+\d+\s+#{ARGUMENT}\s+\S+/i.match?(text)

      redact_country_edit(text) || text
    end

    # `edit c <selector> [<key> <value>]...`: rebuild the line with the value
    # paired with the `r` key replaced. Rebuilding beats a pattern because the
    # key can appear at any position among the pairs.
    def self.redact_country_edit(text)
      match = COUNTRY_EDIT.match(text)
      return nil unless match

      selector, *pairs = arguments(match[:rest])
      return nil if selector.nil?

      shown = pairs.each_slice(2).flat_map do |key, value|
        value && key.delete('"').casecmp?("r") ? [ key, "<password>" ] : [ key, value ]
      end
      "#{text[0, text.length - match[:rest].length]}#{[ selector, *shown ].compact.join(" ")}"
    end
  end
end
