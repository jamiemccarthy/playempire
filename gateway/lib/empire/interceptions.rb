module Empire
  # What the gateway does to a command line before it reaches the server, and
  # to the output that comes back.
  #
  # Two rules live here. An interception answers a command the gateway will not
  # forward; a silence forwards the command but throws its output away.
  #
  # Empire matches commands by prefix, so each entry carries the shortest form
  # a 4.4.1 server resolves to that command. Anything shorter the server itself
  # calls ambiguous, so nothing slips past by being abbreviated. If a future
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

    DEFAULT = (PRESENCE + IDENTITY).freeze

    # Deity `edit` on a country can put a password on the wire coming back.
    # With no key it prints the whole nation record, and "Representative <r>"
    # is that record's password field (src/lib/commands/edit.c:231). With the
    # `r` key it names both the old value and the new one.
    #
    # Other country edits — status, BTUs, cash — are left alone, because the
    # setup path needs to see whether they worked.
    COUNTRY_EDIT = /\A\s*ed(i(t)?)?\s+c\S*\s+(?<rest>.*)\z/i

    def self.password_bearing_edit?(line)
      match = COUNTRY_EDIT.match(line.to_s)
      return false unless match

      # `edit c <selector> [<key> <value>]...`: everything after the selector
      # alternates key, value.
      selector, *pairs = match[:rest].split(" ")
      return false if selector.nil?

      pairs.empty? || pairs.each_slice(2).any? { |key, _value| key.casecmp?("r") }
    end

    SILENCES = [
      Session::Silence.new(
        reason: :password, matches: method(:password_bearing_edit?)
      )
    ].freeze
  end
end
