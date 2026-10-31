# How often one Empire command may be repeated, for the few commands this app
# holds to a rate of its own.
#
# Most of Empire's 183 commands need no limit here, because Empire charges them
# BTUs and its own economy is the throttle. These cost nothing, so nothing
# on the Empire side slows them down: three either read the container's
# filesystem or put free-form text where every player will see it, four are
# diplomacy and bulk table reads that are fine at a conversational rate and not
# at a machine one, and the listings print a line per sector or unit, which is
# ordinary play when typed and a steady load of large broadcasts when scripted.
#
# `declare` is the exception. Its 2 BTUs are too weak a brake on rapidly
# flipping relations, which is how one player spams another with the telegram
# notice a change raises, so it shares the relaxed tier (D-43).
#
# Matching is by prefix, because Empire itself resolves a command that way
# (`comtch`, src/lib/subs/mtch.c): "ann" runs `announce` and "x" runs `xdump`.
# Comparing against the whole word would be bypassed by typing four characters.
# Each entry's minimum abbreviation is the shortest form that resolves for an
# active country, taken from EmpireCommands::PrefixResolver, the one prefix
# rule (D-53). It is computed against the commands that country can *see*,
# because comtch filters by permit before it matches, which makes some
# prefixes shorter than the full table would suggest. Shorter is the number
# that matters — a longer one would let a valid abbreviation through
# unlimited.
class EmpireCommandLimit
  STRICT = :strict
  RELAXED = :relaxed
  # One allowance shared by every command in the tier, so moving between them
  # buys nothing.
  LISTING = :listing

  attr_reader :command, :minimum_abbreviation, :tier

  def initialize(command:, tier:)
    @command = command
    @minimum_abbreviation = EmpireCommands::PrefixResolver.minimum_abbreviation(command)
    @tier = tier
    freeze
  end

  ALL = [
    # `apropos` opens every file in the info directory and scans it
    # (src/lib/commands/info.c). `announce` writes text every player reads.
    # `name` renames any number of your own ships in one command, so naming a
    # whole fleet costs one of these.
    new(command: "apropos",  tier: STRICT),
    new(command: "announce", tier: STRICT),
    new(command: "name",     tier: STRICT),

    # Diplomacy, and the one command that reads a whole table. Empire already
    # narrows who can be reached — `wall` goes to allies only and `flash` needs
    # a friendly relation, both checked in sendmessage (src/lib/commands/flash.c)
    # — so the job here is only to stop a flood, not to ration a conversation.
    # `declare` is here too: flipping relations is how one player spams another
    # with the notice a change raises, and its 2 BTU cost is too weak a brake
    # (D-43).
    new(command: "telegram", tier: RELAXED),
    new(command: "flash",    tier: RELAXED),
    new(command: "wall",     tier: RELAXED),
    new(command: "declare",  tier: RELAXED),
    new(command: "xdump",    tier: RELAXED),

    # The free commands that print a line per sector, ship, plane, land unit
    # or nuke, or draw a map (cost 0 in src/lib/player/empmod.c), and
    # `newspaper`, which prints every story in its window. One allowance covers
    # them all, generous for typing and far below a script's rate.
    *%w[
      map bmap lmap lbmap smap sbmap pmap pbmap nmap nbmap sect survey
      census commodity resource sinfrastructure production neweff level cutoff starvation
      ship land plane nuke cargo lcargo sstat lstat pstat
      dump sdump ldump pdump ndump
      newspaper
    ].map { |command| new(command: command, tier: LISTING) }
  ].freeze

  # The limit covering this line, or nil if no limit does.
  def self.for(line)
    word = line.to_s.strip.split(/\s+/).first.to_s.downcase
    return nil if word.empty?

    ALL.find { |limit| limit.matches?(word) }
  end

  def matches?(word) = word.length >= minimum_abbreviation && command.start_with?(word)

  # What the count is kept under: the tier for a shared one, otherwise the
  # command alone.
  def allowance = tier == LISTING ? tier.to_s : command
end
