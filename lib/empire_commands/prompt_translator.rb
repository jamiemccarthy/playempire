# frozen_string_literal: true

require_relative "prefix_resolver"

module EmpireCommands
  # Puts a question Empire asks mid-command into plain English. A plain Ruby
  # class with no Rails dependency.
  #
  # Empire's questions are terse and sometimes cryptic — the path prompt is
  # just "<127.0: c 0,0>". Each rule here matches one prompt format exactly as
  # the server prints it, and returns what the question means and a short hint
  # for what to type. The rules are grouped by the C file that asks the
  # question (under src/lib in the server source), and were written from that
  # code rather than from the prompt's wording. A question with no rule gets
  # nil, and the page shows Empire's own text alone.
  #
  # prompt_catalog.yml lists every question a player can be asked, with a
  # sample of each; its spec checks that every sample has a rule here or a
  # reason to be left out. `bin/empire-prompts todo` lists the gaps.
  #
  # `command` is the first word of the command line that asked, as the player
  # typed it (possibly abbreviated), or nil. It is resolved to the full
  # command name before the rules see it, and only changes the wording where
  # one prompt serves several commands.
  class PromptTranslator
    # One button under a question: `label` is what the player reads, `text`
    # is exactly what goes into the answer field.
    Choice = Data.define(:label, :text)

    # `choices` is empty for a question whose answer is free-form. Otherwise
    # it lists every answer worth offering, taken from what the C code that
    # reads the answer accepts. An answer that would be empty is never
    # offered: the button would put nothing in the field, and an empty answer
    # means different things to different questions.
    Translation = Data.define(:meaning, :hint, :choices) do
      def initialize(meaning:, hint:, choices: [])
        super
      end
    end

    # dchr[] mnemonics and names, from src/lib/global/sect.config.
    DESIGNATIONS = {
      "." => "sea", "^" => "mountain", "s" => "sanctuary", "\\" => "wasteland",
      "-" => "wilderness", "c" => "capital", "u" => "uranium mine", "p" => "park",
      "d" => "defense plant", "i" => "shell industry", "m" => "mine",
      "g" => "gold mine", "h" => "harbor", "w" => "warehouse", "*" => "airfield",
      "a" => "agribusiness", "o" => "oil field", "j" => "light manufacturing",
      "k" => "heavy manufacturing", "f" => "fortress", "t" => "technical center",
      "r" => "research lab", "n" => "nuclear plant", "l" => "library/school",
      "+" => "highway", ")" => "radar installation", "!" => "headquarters",
      "#" => "bridge head", "=" => "bridge span", "b" => "bank", "%" => "refinery",
      "e" => "enlistment center", "~" => "plains", "@" => "bridge tower"
    }.freeze

    # Table names as ef_nameof prints them (src/lib/common/filetable.c), in
    # the words a player would use.
    TABLE_NAMES = {
      "ship" => "ships", "plane" => "planes", "land" => "land units", "nuke" => "nukes",
      "nat" => "countries", "loan" => "loans"
    }.freeze

    NUMBER = "\\d+(?:\\.\\d+)?"
    COORD = "-?\\d+,-?\\d+"

    DIRECTIONS_HINT = "direction letters (y u g j b n), or h to stop"
    PATH_HINT = "more direction letters (y u g j b n), or h to finish here"
    COMMODITY_HINT = "a commodity letter: c civilians, m military, f food, g guns, s shells, …"
    SECTORS_HINT = "x,y, an area like -2:2,-2:2, # for your realm, or * for everything"
    SHIPS_HINT = "ship numbers like 1/2/3, or a fleet letter"
    LAND_UNITS_HINT = "land unit numbers like 1/2/3, or an army letter"
    # confirm() in src/lib/subs/askyn.c: only an answer starting with y or Y
    # goes ahead.
    CONFIRM_HINT = "y to go ahead; anything else, including an empty answer, cancels"
    COUNTRY_HINT = "a country name or number"

    # askyn() in src/lib/subs/askyn.c accepts y, Y, n and N and asks again on
    # anything else, an empty answer included. confirm() and the questions
    # that read only the first letter themselves go ahead on y and treat every
    # other answer as no, so "n" is a plain refusal for all of them. A few
    # (build's "of them", demobilize's reserve) read a lowercase letter only,
    # so the buttons send lowercase.
    YES_NO = [ Choice.new("Yes", "y"), Choice.new("No", "n") ].freeze
    # att_prompt() in src/lib/subs/attsub.c: an uppercase Y or N answers for
    # the unit's whole army, q calls the attack off, an empty answer is n.
    ATTACK_UNIT_CHOICES = [
      Choice.new("Yes", "y"), Choice.new("No", "n"),
      Choice.new("Yes, whole army", "Y"), Choice.new("No, whole army", "N"),
      Choice.new("Quit", "q")
    ].freeze
    SHIP_LAND_PLANE = [
      Choice.new("Ships", "s"), Choice.new("Land units", "l"), Choice.new("Planes", "p")
    ].freeze

    class << self
      # Returns a Translation, or nil for a question with no rule.
      def translate(question, command: nil)
        text = question.to_s.strip
        name = full(command)
        RULES.each do |pattern, build|
          match = pattern.is_a?(String) ? (pattern == text ? text : nil) : pattern.match(text)
          return build.call(match, name) if match
        end
        nil
      end

      private

      def say(meaning, hint, choices = []) = Translation.new(meaning: meaning, hint: hint, choices: choices)

      # A rule for a question asked in exactly these words.
      def fixed(text, meaning, hint, choices = [])
        [ text, ->(_match, _command) { say(meaning, hint, choices) } ]
      end

      # A rule for a question several commands ask in the same words:
      # `answers` maps a full command name to [meaning, hint, choices], with
      # :default for any other.
      def per_command(text, answers)
        [ text, ->(_match, command) { say(*answers.fetch(command) { answers.fetch(:default) }) } ]
      end

      # The full name of the command the player typed, the way Empire's own
      # prefix matching reads it; nil if it matches none, or several.
      def full(command)
        word = command.to_s.downcase
        return nil if word.empty?

        PrefixResolver.resolve(word)&.name
      rescue PrefixResolver::AmbiguousError
        nil
      end

      def designation(letter)
        DESIGNATIONS.fetch(letter, "a #{letter} sector")
      end

      def table(name) = TABLE_NAMES.fetch(name, "#{name}s")
    end

    # [pattern, ->(match, command) { Translation }], tried in order against
    # the question with surrounding whitespace removed. A String pattern must
    # equal the question exactly.
    RULES = [
      # --- Shared questions (subs/) ---------------------------------------

      # subs/move.c: the path prompt of move, test and explore, shown after
      # the typed path runs out or a step is refused. The goods move only once
      # the path is finished, so the sector here is where the path so far
      # ends, not where anything is.
      [ /\A<(#{NUMBER}): (\S) (#{COORD})>\z/o, lambda do |m, command|
        doing = { "explore" => "Exploring", "test" => "Testing a move" }.fetch(command, "Moving")
        say("#{doing}: the path so far ends at #{m[3]} (#{designation(m[2])}), " \
            "with #{m[1]} mobility left. Nothing moves until you finish.", PATH_HINT)
      end ],

      # subs/unitsub.c: the path prompt of navigate and march, for the group
      # of ships or land units moving together (highest mobility first).
      [ /\A<(#{NUMBER}):(#{NUMBER}): (#{COORD})>\z/o, lambda do |m, command|
        units = { "navigate" => "ships", "march" => "land units" }.fetch(command, "units")
        mobility = m[1] == m[2] ? "#{m[1]} mobility" : "between #{m[2]} and #{m[1]} mobility"
        say("Your #{units} are at #{m[3]}, with #{mobility} left.", DIRECTIONS_HINT)
      end ],

      # subs/paths.c, getpath: the flight path of fly, bomb, drop, paradrop
      # and recon, counting the letters typed so far. An empty answer ends the
      # path where it is.
      [ /\A<(\d+): (#{COORD})>\z/o, lambda do |m, _command|
        say("Flight path: #{m[1]} steps so far, ending over #{m[2]}.",
            "more direction letters (y u g j b n); h or an empty answer ends the path here")
      end ],

      # subs/snxtsct.c: any command that takes a set of sectors.
      fixed("(sects)?", "Which sectors?", SECTORS_HINT),

      # subs/snxtitem.c: any command that takes a set of ships, planes, land
      # units, nukes, countries or loans, when it names no prompt of its own.
      [ /\A(ship|plane|land|nuke|nat|loan)\(s\)\?\z/, lambda do |m, _command|
        hint = m[1] == "nat" ? "#{COUNTRY_HINT}, a list like 1/2/3, or * for all" :
                               "a number, a list like 1/2/3, a group letter, or a sector x,y"
        say("Which #{table(m[1])}?", hint)
      end ],

      # subs/whatitem.c prompts: move, deliver, threshold; explore's own
      # check (commands/expl.c) takes only civilians and military.
      [ /\A(?:move what\?|deliver what\?|What commodity\?)\z/, lambda do |_m, _command|
        say("Which commodity?", COMMODITY_HINT)
      end ],
      fixed("explore with what? (civ/mil)", "Explore with civilians or military?", "c or m",
            [ Choice.new("Civilians", "c"), Choice.new("Military", "m") ]),

      # subs/control.c: asked before a move would leave a sector with no one
      # in it. askyn() asks again until the answer starts with y or n.
      [ /\ADo you really want to abandon (#{COORD}) \[yn\]\?\z/o, lambda do |m, _command|
        say("This would leave #{m[1]} empty, and you would lose it. Go ahead?", "y or n", YES_NO)
      end ],

      # subs/maps.c: `bmap revert`. The bmap is the map you can draw on with
      # bdes; reverting copies what your country has actually seen over it.
      fixed("Are you sure you want to revert your bmap?",
            "Replace your bmap with what your country has actually seen, losing any changes made with bdes?",
            CONFIRM_HINT, YES_NO),

      # subs/plnsub.c: shared by the plane commands.
      fixed("escort(s)?", "Which planes fly along as escorts?",
            "plane numbers like 1/2/3, a wing letter, or an empty answer for none"),
      fixed("assembly point?",
            "Where do the planes gather before setting off? It must be a sector you or an ally owns, " \
            "or hold one of your or an ally's ships.",
            "x,y"),
      fixed("Carrier #?", "Which carrier should the planes land on?",
            "a ship number; an empty answer lands them in the sector instead"),

      # subs/attsub.c: attack, assault, board, lboard and paradrop.
      [ /\AUse (fort|ship|land|plane) support\?\z/, lambda do |m, _command|
        who = { "fort" => "forts", "ship" => "ships", "land" => "land units", "plane" => "planes" }.fetch(m[1])
        say("Should your #{who} support this attack?", "y yes; anything else no", YES_NO)
      end ],
      [ /\ANumber of mil from (.+?)(?: at (#{COORD}))? \(max (\d+)\) :\z/o, lambda do |m, _command|
        from = m[2] ? "#{m[1]} at #{m[2]}" : m[1]
        say("How many military from #{from} join the attack?", "a number up to #{m[3]}")
      end ],
      [ /\A(attack|assault|paradrop|board|lboard|defend) with (.+?) (?:in|on) (.+) \((.) (\d+)%\) \[ynYNq\?\]\z/, lambda do |m, _command|
        action = { "lboard" => "boarding", "board" => "boarding" }.fetch(m[1], m[1])
        army = m[4] == "~" ? "in no army" : "army #{m[4]}"
        say("Should #{m[2]} (#{m[5]}% efficient, #{army}) join the #{action} from #{m[3]}?",
            "y yes, n no, Y or N for its whole army, q to call off the whole attack",
            ATTACK_UNIT_CHOICES)
      end ],
      [ /\AMove in with (.+) \((.) (\d+)%\) \[ynYNq\?\]\z/, lambda do |m, _command|
        say("Should #{m[1]} move into the sector you attacked?",
            "y yes, n no, Y or N for its whole army, q to quit", ATTACK_UNIT_CHOICES)
      end ],
      [ /\AHow many mil to move in from (#{COORD}) \((\d+) max\)\?\z/o, lambda do |m, _command|
        say("The sector is yours. How many military from #{m[1]} should move in?",
            "a number up to #{m[2]}; an empty answer moves none")
      end ],

      # --- Commands (commands/) -------------------------------------------

      # arm.c
      [ /\ANuclear device for (.+):\z/, lambda do |m, _command|
        say("Which nuclear warhead should #{m[1]} carry?", "the warhead's number (the nuke command lists yours)")
      end ],
      fixed("Airburst [n]?", "Should the warhead burst in the air rather than on the ground?",
            "y for an airburst; anything else sets a groundburst",
            [ Choice.new("Airburst", "y"), Choice.new("Groundburst", "n") ]),

      # army.c, flee.c, wing.c, stoc.c: group letters.
      fixed("army?", "Which army should these land units join?", "one letter, or ~ to take them out of any army"),
      fixed("fleet?", "Which fleet should these ships join?", "one letter, or ~ to take them out of any fleet"),
      fixed("wing?", "Which wing should these planes join?", "one letter, or ~ to take them out of any wing"),
      fixed("stockpile?", "Which stockpile should these nukes join?", "one letter, or ~ to take them out of any stockpile"),

      # atta.c, assa.c
      per_command("Sector :",
                  "assault" => [ "Which sector to assault from a ship?", "x,y, like 2,0" ],
                  default: [ "Which sector to attack?", "x,y, like 2,0" ]),
      fixed("Assault from ship #", "Which ship should the assault come from? Only one ship can assault at a time.",
            "a ship number"),

      # bdes.c: draws on your own map only.
      [ /\A(#{COORD}) '(.)'  desig\?\z/o, lambda do |m, _command|
        now = m[2] == " " ? "nothing" : "'#{m[2]}'"
        say("What should your map show at #{m[1]}? It shows #{now} now. This changes only your map, not the sector.",
            "one character, like a designation letter")
      end ],

      # boar.c, lboard.c
      fixed("Victim ship #?", "Which ship to board?", "the enemy ship's number"),
      fixed("Victim land unit #?", "Which land unit to board?", "the enemy land unit's number"),
      per_command("Boarding party from?",
                  "lboard" => [ "Which of your sectors does the boarding party come from?", "x,y" ],
                  default: [ "Where does the boarding party come from?", "x,y of one of your sectors, or one of your ship numbers" ]),

      # bomb.c
      fixed("pinpoint, or strategic?",
            "Pinpoint bombing, which aims at particular targets, or strategic bombing of the sector itself?",
            "p or s", [ Choice.new("Pinpoint", "p"), Choice.new("Strategic", "s") ]),
      fixed("Bomb what? (ship, plane, land unit, efficiency, commodities)", "What should the bombers aim at?",
            "s ship, p plane, l land unit, e efficiency, or c commodities"),
      fixed("commodity to bomb?", "Which commodity in the sector to bomb?", COMMODITY_HINT),
      [ /\A(.+), (\d+) bombs\.  Target \('~' to skip\)\?\z/, lambda do |m, _command|
        say("What should #{m[1]}, carrying #{m[2]} bombs, hit?",
            "a target's number, ? to list them, or ~ to hold this plane's bombs")
      end ],

      # buil.c
      fixed("Build (ship, nuke, bridge, plane, land unit, tower)?", "What kind of thing to build?",
            "ship, plane, land, nuke, bridge, or tower"),
      [ /\A(Ship|Plane|Land unit|Nuke) type\?\z/, lambda do |m, _command|
        kind = m[1].downcase
        say("Which type of #{kind}?", "a type name; `show #{kind.split.first} build` lists them")
      end ],
      [ /\AAre you sure that you want to build (\d+) of them\?\z/, lambda do |m, _command|
        say("Really build #{m[1]} of them?", "y to go ahead; anything else cancels", YES_NO)
      end ],
      [ /\Abuild (span|tower) in what direction\?\z/, lambda do |m, _command|
        say("Which way should the bridge #{m[1]} go?", "a direction letter (y u g j b n)")
      end ],

      # buy.c: bids on a lot listed by the market command.
      fixed("Commodity you want to buy:", "Which commodity to buy on the market?", COMMODITY_HINT),
      fixed("Which lot are you bidding on:", "Which lot to bid on? The listing above shows them.", "a lot number"),
      fixed("How much per unit:", "What is your bid per unit? The total is this times the lot size, plus the market's tax.",
            "a price, like 1.5"),
      fixed("destination sector :", "Which of your warehouses or harbors should receive the goods?", "x,y"),

      # capi.c
      fixed("Sector?", "Which sector should become your capital? It must be a capital or mountain you own.", "x,y"),

      # coll.c
      fixed("Collect on loan #", "Which overdue loan to collect on?", "a loan number (the ledger command lists them)"),
      fixed("What sector do you wish to confiscate?",
            "Which of the debtor's sectors to take in payment? It must be next to one of yours.", "x,y"),

      # cons.c
      [ /\A(\w+) number\?\z/, lambda do |m, _command|
        say("Which #{m[1].downcase} offer to consider?", "its number")
      end ],
      fixed("Accept, decline or postpone?", "What to do with this loan offer?", "a accept, d decline, or p postpone",
            [ Choice.new("Accept", "a"), Choice.new("Decline", "d"), Choice.new("Postpone", "p") ]),

      # conv.c
      fixed("Number to convert:",
            "How many conquered civilians in each sector should become unfree workers?", "a number"),

      # decl.c
      fixed("alliance, friendly, neutrality, hostility, or war?", "What relation to declare?",
            "a alliance, f friendly, n neutrality, h hostility, or w war",
            [ Choice.new("Alliance", "a"), Choice.new("Friendly", "f"), Choice.new("Neutrality", "n"),
              Choice.new("Hostility", "h"), Choice.new("War", "w") ]),

      # deli.c: the amount kept is rounded down to a multiple of 8.
      [ /\A(#{COORD}) (.+) threshold or direction or 'query'\?\z/o, lambda do |m, _command|
        say("Delivery from #{m[1]} (#{m[2]}): how much should it keep, and which way should it send the rest?",
            "a number to keep then a direction; +N changes only the amount kept; " \
            "a direction letter alone; h stops delivering; q shows the current setting")
      end ],
      [ /\A(#{COORD}) (.+) direction\?\z/o, lambda do |m, _command|
        say("Which way should #{m[1]} (#{m[2]}) deliver?", "a direction letter (y u g j b n), or h to stop delivering")
      end ],

      # demo.c: $5 a head, in sectors at 60% or more.
      fixed("Number to demobilize :", "How many military in each sector should become civilians? It costs $5 each.",
            "a number; -N leaves N military in each sector"),
      fixed("New civilians on active reserve? (y/n)",
            "Should the new civilians join your military reserve, ready to be enlisted again?", "y or n", YES_NO),

      # desi.c
      [ /\A(#{COORD}) (\d+)% (.+?)  desig\?\z/o, lambda do |m, _command|
        say("What should #{m[1]} (#{m[2]}% #{m[3]}) become?", "a sector-type letter, like m mine or a agribusiness")
      end ],

      # dist.c
      fixed("Distribution sector?", "Which sector should these sectors distribute through, usually a warehouse?",
            "x,y; . or h stops this sector distributing"),

      # drop.c, fly.c
      fixed("Drop off what?", "Which commodity should the planes drop?", COMMODITY_HINT),
      fixed("transport what?", "What cargo should the planes carry?", "#{COMMODITY_HINT}, or an empty answer for none"),

      # enli.c
      [ /\ANumber to enlist \(max (\d+)\) :\z/, lambda do |m, _command|
        say("How many civilians in each sector should enlist as military? At most #{m[1]}.",
            "a number; -N enlists until each sector has N military")
      end ],

      # move.c, expl.c: the source sector, then the amount.
      # path.c asks the same words for a different purpose.
      per_command("from sector :",
                  "path" => [ "Which sector's route to its distribution sector should the map show?",
                              "x,y of one of your sectors" ],
                  default: [ "Which sector should they leave from?", "x,y, like 0,0" ]),
      [ /\ANumber of (.+) to (move|explore with)\? \(max (\d+)\)\z/, lambda do |m, _command|
        say("How many #{m[1]}? This sector has #{m[3]}.", "a number up to #{m[3]}")
      end ],
      [ /\ANumber of (.+) to test move\?\z/, lambda do |m, _command|
        say("How many #{m[1]} to test the move with? Nothing actually moves.", "a number")
      end ],

      # fort.c, work.c: both spend a land unit's mobility.
      per_command("Amount:",
                  "work" => [ "How much mobility should each engineering unit spend raising its sector's efficiency?",
                              "a number; 6 mobility raises a sector 1% for a unit at 100%" ],
                  default: [ "How much mobility should each land unit spend fortifying?", "a number" ]),

      # grin.c
      fixed("Sectors?", "Which sectors should grind gold bars back into dust?", SECTORS_HINT),
      fixed("amount :", "How many bars to grind in each sector?", "a number"),

      # hard.c
      fixed("Increase by?", "How much more should these missiles' silos be hardened?", "a number"),

      # improve.c
      fixed("Improve what ('road', 'rail' or 'defense')?", "Which kind of infrastructure to improve?",
            "road, rail, or defense"),
      [ /\ASector (#{COORD}) has a (.+) of (\d+)%\.  Improve how much\?\z/o, lambda do |m, _command|
        say("#{m[1]}'s #{m[2]} is at #{m[3]}%. How many points to add?",
            "a number up to #{100 - m[3].to_i}; an empty answer skips this sector")
      end ],

      # laun.c: missiles and satellites.
      fixed("Target satellite?", "Which satellite should the anti-satellite missile hit?", "the satellite's number"),
      fixed("Target ship?", "Which ship should the missile hit?", "a ship number"),
      fixed("Target sector?", "Which sector should it head for?", "x,y"),
      fixed("Geostationary orbit?", "Should the satellite stay over one spot instead of circling the world?",
            "y to stay put; n or an empty answer to orbit",
            [ Choice.new("Stay put", "y"), Choice.new("Orbit", "n") ]),

      # load.c: what to load, onto which ships or units, then how much.
      [ /\AWhat commodity \(or 'plane' or 'land'\)\?\z/, lambda do |_m, command|
        say("What to #{command&.match?(/\Al?unload\z/) ? "unload" : "load"}: a commodity, planes, or land units?",
            "a commodity letter like c, or plane, or land")
      end ],
      [ /\A(Ship|Unit)\(s\):\z/, lambda do |m, _command|
        what = m[1] == "Ship" ? "ships" : "land units"
        say("Which #{what}?", "a number, a list like 1/2/3, or a group letter")
      end ],
      [ /\ANumber of (.+) to (load onto|unload from) (.+) at (#{COORD})\?\z/o, lambda do |m, _command|
        say("How many #{m[1]} to #{m[2]} #{m[3]} at #{m[4]}?",
            "a number; -N loads or unloads until it holds exactly N")
      end ],
      [ /\A(Plane|Land unit)\(s\) to (load onto|unload from) (.+)\?\z/, lambda do |m, _command|
        say("Which #{m[1].downcase}s to #{m[2]} #{m[3]}?", "a number or a list like 1/2/3")
      end ],

      # tend.c, lten.c: ships handing things to other ships or land units.
      # A negative amount takes that many back.
      fixed("Tend what commodity (or 'land')?", "What should the ships hand over: a commodity, or land units?",
            "a commodity letter, or land"),
      fixed("Transfer what commodity?", "Which commodity should the ships hand to land units?", COMMODITY_HINT),
      fixed("Tender(s)?", "Which ships do the handing over?", SHIPS_HINT),
      [ /\ANumber of (.+) to tend from (.+)\?\z/, lambda do |m, _command|
        say("How many #{m[1]} should #{m[2]} hand over?",
            "a number; a negative number takes that many back; an empty answer skips this ship")
      end ],
      [ /\ALand unit\(s\) to tend from (.+)\?\z/, lambda do |m, _command|
        say("Which land units should #{m[1]} pass to another ship?", "land unit numbers like 1/2/3")
      end ],
      fixed("Ships to be tended?", "Which ships receive them?", SHIPS_HINT),
      fixed("Ship to be tended?", "Which ship should the land unit move to?", "a ship number"),
      fixed("Units to be tended?", "Which land units receive them?", LAND_UNITS_HINT),

      # map.c: the unit maps (lmap, pmap, smap, nmap and their bmap forms)
      # can also center on a unit.
      [ /\A\(sects, (ship|plane|land|nuke)\)\?\z/, lambda do |m, _command|
        unit = { "land" => "land unit" }.fetch(m[1], m[1])
        say("Which area to map, or which #{unit} to map around?",
            "an area like -5:5,-5:5, # for your realm, or a #{unit} number")
      end ],

      # mark.c
      fixed("What commodity (or 'all')?", "Which commodity's market to show?", "a commodity letter, or all"),

      # mfir.c
      fixed("Firing from ship(s), sect(s), or land unit(s)?", "What is firing: ships, forts, or land units?",
            "ship, sect, or land"),
      fixed("Firing from?", "Which ones fire?", "numbers like 1/2/3, or sectors x,y"),
      fixed("Firing at?", "What should they fire at?", "a sector x,y or a ship number; an empty answer skips this one"),

      # mine.c: sea mines are made of shells; a land unit's are limited by
      # its mobility.
      fixed("Drop how many mines from each ship?", "How many mines should each minelayer drop here? Each uses a shell.",
            "a number"),
      [ /\ADrop how many mines from (.+)\?\z/, lambda do |m, _command|
        say("How many mines should #{m[1]} lay in its sector?", "a number, no more than its mobility; 0 skips it")
      end ],

      # miss.c
      fixed("Ship, plane or land unit (p,sh,la)?", "What gets the mission: ships, planes, or land units?",
            "sh, p, or la"),
      fixed("Mission (int, sup, osup, dsup, esc, res, air, query, clear)?", "Which mission?",
            "int interdiction, sup support, osup attack support, dsup defense support, esc escort, " \
            "res reserve, air air defense, query shows the current ones, clear cancels"),
      fixed("operations point?", "Where should the mission be centred?", "x,y, or . for where each one is now"),

      # mora.c: whenever a land unit takes a hit, it may break off and retreat.
      [ /\ANew retreat percentage for (.+) \(min (\d+)%\)\?\z/, lambda do |m, _command|
        say("How readily should #{m[1]} retreat when hit in combat? Higher means it breaks off sooner.",
            "a percentage from #{m[2]} to 100")
      end ],

      # name.c
      fixed("Name?", "What should this ship be called?", "a name, or ~ to clear it"),

      # offe.c: loans.
      fixed("Lend to?", "Which country to offer a loan to?", COUNTRY_HINT),
      [ /\ASize of loan for country #(\d+)\? \(max (\d+)\)\z/, lambda do |m, _command|
        say("How much to lend country ##{m[1]}?", "an amount up to $#{m[2]}")
      end ],
      fixed("Duration? (days, max 7)", "How many days until the loan is due?", "1 to 7"),
      fixed("Interest rate? (from 5 to 25%)", "What interest rate?", "a percentage from 5 to 25"),

      # orig.c
      fixed("New origin (sector or country) :",
            "Which sector should be 0,0 in your coordinates? This changes only how coordinates are shown to you.",
            "a sector x,y, or an allied country's name or number"),

      # rada.c: radar and lradar.
      [ /\ARadar from \((ship|land) # or sector\(s\)\) :\z/, lambda do |m, _command|
        unit = m[1] == "land" ? "land unit" : "ship"
        say("Where to scan from?", "a #{unit} number, or sectors x,y")
      end ],

      # rang.c
      fixed("New range?", "How far should these planes go on missions? It can't exceed each plane's maximum range.",
            "a number"),

      # rea.c: asked after the telegrams are shown, in one of two wordings
      # picked at random. Only an answer starting with y deletes them.
      fixed("Shall I burn it?", "Delete this telegram?", "y deletes it; anything else keeps it", YES_NO),
      fixed("Forget this one?", "Delete this telegram?", "y deletes it; anything else keeps it", YES_NO),
      fixed("Delete these telegrams?", "Delete these telegrams?", "y deletes them; anything else keeps them", YES_NO),
      fixed("Into the shredder, boss?", "Delete these telegrams?", "y deletes them; anything else keeps them", YES_NO),
      # The wording rea.c had in place of "Delete these telegrams?" in game
      # images built before empserver-docker's sensitivity-adjustments
      # branch, which the pinned production image still is. Drop it once
      # no running game uses such an image.
      fixed("Can I throw away these old love letters?", "Delete these telegrams?",
            "y deletes them; anything else keeps them", YES_NO),

      # reje.c
      fixed("reject or accept?", "Start refusing, or accept again?", "r reject or a accept",
            [ Choice.new("Reject", "r"), Choice.new("Accept", "a") ]),
      fixed("mail, loans, or announcements?", "Which kind of message?", "m mail, l loans, or a announcements",
            [ Choice.new("Mail", "m"), Choice.new("Loans", "l"), Choice.new("Announcements", "a") ]),

      # repa.c, shark.c
      fixed("Repay loan #?", "Which loan to repay?", "a loan number (the ledger command lists them)"),
      fixed("amount?", "How much to pay?", "an amount in dollars"),
      fixed("Transfer which loan #:", "Which defaulted loan to buy?", "a loan number"),

      # rese.c
      fixed("Which lot :", "Which of your lots to reprice?", "a lot number"),
      fixed("New (lower) price:", "What lower price? 0 takes the lot off the market and returns the goods to where they were sold from.",
            "a price below the current one, or 0 to withdraw"),

      # retr.c: retreat and lretreat.
      fixed("Retreat path, or q to query?", "Which way should they flee when a retreat condition is met?",
            "direction letters (y u g j b n), or q to show the current orders"),
      fixed("Retreat conditions ('?' to list available ones)?", "When should they retreat?",
            "one or more condition letters; ? lists them"),

      # rout.c
      fixed("What item?", "Which commodity's delivery routes to show?", COMMODITY_HINT),

      # scra.c, scut.c, upgr.c
      per_command("Ship, land, or plane?",
                  "scuttle" => [ "What to scuttle: ships, land units, or planes?", "s, l, or p", SHIP_LAND_PLANE ],
                  "upgrade" => [ "What to upgrade: ships, land units, or planes?", "s, l, or p", SHIP_LAND_PLANE ],
                  default: [ "What to scrap: ships, land units, or planes?", "s, l, or p", SHIP_LAND_PLANE ]),
      [ /\AReally (scrap|scuttle) (\d+) (ship|plane|land)s? \[n\]\?\z/, lambda do |m, _command|
        say("Really #{m[1]} #{m[2]} of your #{table(m[3])}? This can't be undone.", CONFIRM_HINT, YES_NO)
      end ],
      [ /\AAre you really sure that you want to scrap (.+) \(n\)\?\z/, lambda do |m, _command|
        say("#{m[1]} is a trade ship, and only scuttling a trade ship earns money. Scrap it anyway?",
            CONFIRM_HINT, YES_NO)
      end ],
      [ /\AAre you sure you want to scuttle (.+)\?\z/, lambda do |m, _command|
        say("Scuttling #{m[1]} here earns nothing. Scuttle it anyway?", CONFIRM_HINT, YES_NO)
      end ],

      # sell.c: sold from a warehouse or harbor.
      fixed("Commodity you want to sell:", "Which commodity to sell?", COMMODITY_HINT),
      fixed("Sector to sell from:", "Which of your warehouses or harbors holds the goods?", "x,y"),
      fixed("Quantity:", "How many to sell?", "a number; -N sells all but N"),
      fixed("Price per unit:", "What price per unit?", "a price, like 2.5; 0 cancels"),

      # set.c: ships, planes, land units and nukes for sale.
      fixed("Ship, plane, land unit or nuke?", "What kind of thing to put up for sale?", "ship, plane, land, or nuke"),
      [ /\A(.+) #(\d+); price\?\z/, lambda do |m, _command|
        say("What price for #{m[1]} ##{m[2]}?", "a price in dollars; 0 takes it off the market")
      end ],

      # shar.c
      fixed("Share bmap with which country?", "Which friendly country gets a copy of your bmap?", COUNTRY_HINT),

      # shoo.c
      fixed("Shoot what <civ or uw>", "Shoot civilians or unfree workers?", "c or u",
            [ Choice.new("Civilians", "c"), Choice.new("Unfree workers", "u") ]),
      [ /\Anumber of (.+) to shoot\?\z/, lambda do |m, _command|
        say("How many #{m[1]} to shoot in each sector?", "a number")
      end ],

      # show.c
      fixed("Show what ('?' to list options)?", "Which game table to show?",
            "bridge, item, land, news, nuke, plane, sect, ship, product, tower, or updates"),
      fixed("Build, stats, or capability data (b,s,c)?", "Which part: what it costs to build, its statistics, or its capabilities?",
            "b, s, or c"),

      # stop.c: stop and start.
      per_command("Sector, ship, plane, land unit or nuke?",
                  "start" => [ "Resume production and repairs in what?", "sector, ship, plane, land, or nuke" ],
                  default: [ "Stop production and repairs in what?", "sector, ship, plane, land, or nuke" ]),

      # surv.c
      fixed("commodity or variable?", "What should the map show for each sector?",
            "a commodity like civ or food, or a sector value like eff or mob"),

      # terr.c
      [ /\A(#{COORD}) (\d+)% (.+?)  territory\?\z/o, lambda do |m, _command|
        say("Which territory should #{m[1]} (#{m[2]}% #{m[3]}) belong to?",
            "a number from 0 to 99; an empty answer skips this sector")
      end ],

      # thre.c
      [ /\A(#{COORD}) (.+?)  (?:old threshold (\d+) new|threshold)\?\z/o, lambda do |m, _command|
        now = m[3] ? " It is #{m[3]} now." : ""
        say("How much should #{m[1]} (#{m[2]}) keep before distributing the rest?#{now}", "a number; 0 turns it off")
      end ],

      # torp.c
      fixed("From ship(s)?", "Which ships fire torpedoes?", SHIPS_HINT),
      [ /\AShip (\d+), target\?\z/, lambda do |m, _command|
        say("Which ship should ship ##{m[1]} torpedo?", "the target ship's number")
      end ],

      # trad.c: buying ships, planes, land units and nukes.
      fixed("Which lot to buy:", "Which lot to buy? The list above shows them.", "a lot number"),
      fixed("Destination sector:", "Which of your sectors should it be delivered to?", "x,y"),
      fixed("How much do you bid:", "How much do you bid? A bid under the asking price counts as the asking price.",
            "an amount in dollars"),

      # tran.c
      fixed("transport what (nuke or plane):", "Move nukes or planes?", "n or p",
            [ Choice.new("Nukes", "n"), Choice.new("Planes", "p") ]),

      # xdump.c
      fixed("Table name, or meta?", "Which table to dump? meta describes a table's columns instead.",
            "a table name like sect or ship, or meta"),
      fixed("Table name?", "Which table's columns to describe?", "a table name like sect or ship"),

      # zdon.c: updates on demand.
      fixed("Want update? [Yes|No|Check]", "Are you ready for the next update? It runs when enough countries say yes.",
            "y yes, n no, or c to check your current answer",
            [ Choice.new("Yes", "y"), Choice.new("No", "n"), Choice.new("Check my answer", "c") ])
    ].freeze
  end
end
