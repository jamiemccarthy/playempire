module Empire
  # The commands the gateway answers itself instead of forwarding.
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
  end
end
