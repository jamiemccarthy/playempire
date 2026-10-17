# How often one Empire command may be repeated, for the few commands this app
# holds to a rate of its own.
#
# Most of Empire's 183 commands need no limit here, because Empire charges them
# BTUs and its own economy is the throttle. These cost nothing, so nothing
# on the Empire side slows them down: three either read the container's
# filesystem or put free-form text where every player will see it, and four are
# diplomacy and bulk table reads that are fine at a conversational rate and not
# at a machine one.
#
# `declare` is the exception. Its 2 BTUs are too weak a brake on rapidly
# flipping relations, which is how one player spams another with the telegram
# notice a change raises, so it shares the relaxed tier (D-43).
#
# Matching is by prefix, because Empire itself resolves a command that way
# (`comtch`, src/lib/subs/comtch.c): "ann" runs `announce` and "x" runs `xdump`.
# Comparing against the whole word would be bypassed by typing four characters.
# Each entry carries the shortest form that resolves on the 4.4.1 server this
# deployment pins.
#
# EmpireCommands::PrefixResolver (lib/empire_commands/prefix_resolver.rb)
# implements the same comtch matching for the help pane. This class is about
# rate limiting, not help; PrefixResolver is about help, not rate limiting.
# PrefixResolver could eventually provide the matching here, but for now the
# two coexist.
#
# Those lengths are computed against the commands an active country can *see*,
# not against the whole table, because comtch filters by permit before it
# matches: 14 deity commands and one testing command are invisible to a player,
# which leaves 166 and makes some prefixes shorter than the full table would
# suggest. Shorter is the number that matters — a longer one would let a valid
# abbreviation through unlimited.
class EmpireCommandLimit
  STRICT = :strict
  RELAXED = :relaxed

  attr_reader :command, :minimum_abbreviation, :tier

  def initialize(command:, minimum_abbreviation:, tier:)
    @command = command
    @minimum_abbreviation = minimum_abbreviation
    @tier = tier
    freeze
  end

  ALL = [
    # `apropos` opens every file in the info directory and scans it
    # (src/lib/commands/info.c). `announce` writes text every player reads.
    # `name` renames any number of your own ships in one command, so naming a
    # whole fleet costs one of these.
    new(command: "apropos",  minimum_abbreviation: 2, tier: STRICT),
    new(command: "announce", minimum_abbreviation: 3, tier: STRICT),
    new(command: "name",     minimum_abbreviation: 3, tier: STRICT),

    # Diplomacy, and the one command that reads a whole table. Empire already
    # narrows who can be reached — `wall` goes to allies only and `flash` needs
    # a friendly relation, both checked in sendmessage (src/lib/commands/flash.c)
    # — so the job here is only to stop a flood, not to ration a conversation.
    # `declare` is here too: flipping relations is how one player spams another
    # with the notice a change raises, and its 2 BTU cost is too weak a brake
    # (D-43).
    new(command: "telegram", minimum_abbreviation: 3, tier: RELAXED),
    new(command: "flash",    minimum_abbreviation: 3, tier: RELAXED),
    new(command: "wall",     minimum_abbreviation: 2, tier: RELAXED),
    new(command: "declare",  minimum_abbreviation: 3, tier: RELAXED),
    new(command: "xdump",    minimum_abbreviation: 1, tier: RELAXED)
  ].freeze

  # The limit covering this line, or nil if no limit does.
  def self.for(line)
    word = line.to_s.strip.split(/\s+/).first.to_s.downcase
    return nil if word.empty?

    ALL.find { |limit| limit.matches?(word) }
  end

  def matches?(word) = word.length >= minimum_abbreviation && command.start_with?(word)
end
