# frozen_string_literal: true

module EmpireCommands
  # Puts a question Empire asks mid-command into plain English. A plain Ruby
  # class with no Rails dependency.
  #
  # Empire's questions are terse and sometimes cryptic — the path prompt is
  # just "<127.0: c 0,0>". Each rule here matches one prompt format exactly as
  # the server prints it (the C source is cited beside each), and returns what
  # the question means and a short hint for what to type. A question with no
  # rule gets nil, and the page shows Empire's own text alone.
  #
  # `command` is the first word of the command line that asked, as the player
  # typed it (possibly abbreviated), or nil. It only changes the wording where
  # one prompt serves several commands.
  class PromptTranslator
    Translation = Data.define(:meaning, :hint)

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

    NUMBER = "\\d+(?:\\.\\d+)?"
    COORD = "-?\\d+,-?\\d+"

    DIRECTIONS_HINT = "direction letters (y u g j b n), or h to stop"
    PATH_HINT = "more direction letters (y u g j b n), or h to finish here"
    COMMODITY_HINT = "a commodity letter: c civilians, m military, f food, g guns, s shells, …"
    SECTORS_HINT = "x,y, an area like -2:2,-2:2, # for your realm, or * for everything"

    # [pattern, ->(match, command) { Translation }], tried in order against
    # the question with surrounding whitespace removed.
    RULES = [
      # src/lib/subs/move.c: the path prompt of move, test and explore, shown
      # after the typed path runs out or a step is refused. The goods move only
      # once the path is finished, so the sector here is where the path so far
      # ends, not where anything is.
      [ /\A<(#{NUMBER}): (\S) (#{COORD})>\z/o, lambda do |m, command|
        doing = { "explore" => "Exploring", "test" => "Testing a move" }.fetch(full(command), "Moving")
        Translation.new(
          meaning: "#{doing}: the path so far ends at #{m[3]} (#{designation(m[2])}), " \
                   "with #{m[1]} mobility left. Nothing moves until you finish.",
          hint: PATH_HINT
        )
      end ],

      # src/lib/subs/unitsub.c: the path prompt of navigate and march, for the
      # group of ships or land units moving together.
      [ /\A<(#{NUMBER}):(#{NUMBER}): (#{COORD})>\z/o, lambda do |m, command|
        units = { "navigate" => "ships", "march" => "land units" }.fetch(full(command), "units")
        mobility = m[1] == m[2] ? "#{m[1]} mobility" : "between #{m[2]} and #{m[1]} mobility"
        Translation.new(
          meaning: "Your #{units} are at #{m[3]}, with #{mobility} left.",
          hint: DIRECTIONS_HINT
        )
      end ],

      # whatitem() prompts: move, explore, deliver, threshold, load/unload.
      [ /\A(?:move what\?|explore with what\? \(civ\/mil\)|deliver what\?|What commodity\?)\z/, lambda do |_m, _command|
        Translation.new(meaning: "Which commodity?", hint: COMMODITY_HINT)
      end ],
      [ /\AWhat commodity \(or 'plane' or 'land'\)\?\z/, lambda do |_m, command|
        Translation.new(meaning: "What to #{full(command)&.start_with?("u") ? "unload" : "load"}: a commodity, planes, or land units?",
                        hint: "a commodity letter like c, or plane, or land")
      end ],

      # move.c / expl.c: the source sector, then the amount.
      [ /\Afrom sector :\z/, lambda do |_m, _command|
        Translation.new(meaning: "Which sector should they leave from?", hint: "x,y, like 0,0")
      end ],
      [ /\ANumber of (.+) to (move|explore with)\? \(max (\d+)\)\z/, lambda do |m, _command|
        Translation.new(meaning: "How many #{m[1]}? This sector has #{m[3]}.", hint: "a number up to #{m[3]}")
      end ],
      [ /\ANumber of (.+) to test move\?\z/, lambda do |m, _command|
        Translation.new(meaning: "How many #{m[1]} to test the move with? Nothing actually moves.", hint: "a number")
      end ],

      # snxtsct(): any command that takes a set of sectors.
      [ /\A\(sects\)\?\z/, lambda do |_m, _command|
        Translation.new(meaning: "Which sectors?", hint: SECTORS_HINT)
      end ],

      # snxtitem(): any command that takes a set of ships, planes, units or nukes.
      [ /\A(ship|plane|land unit|nuke)\(s\)\?\z/, lambda do |m, _command|
        Translation.new(meaning: "Which #{m[1]}s?",
                        hint: "a number, a list like 1/2/3, a group letter, or a sector x,y")
      end ],

      # desi.c
      [ /\A(#{COORD}) (\d+)% (.+?)  desig\?\z/o, lambda do |m, _command|
        Translation.new(meaning: "What should #{m[1]} (#{m[2]}% #{m[3]}) become?",
                        hint: "a sector-type letter, like m mine or a agribusiness")
      end ],

      # buil.c
      [ /\ABuild \(ship, nuke, bridge, plane, land unit, tower\)\?\z/, lambda do |_m, _command|
        Translation.new(meaning: "What kind of thing to build?", hint: "ship, plane, land, nuke, bridge, or tower")
      end ],
      [ /\A(Ship|Plane|Land unit|Nuke) type\?\z/, lambda do |m, _command|
        kind = m[1].downcase
        Translation.new(meaning: "Which type of #{kind}?",
                        hint: "a type name; `show #{kind.split.first} build` lists them")
      end ],
      [ /\AAre you sure that you want to build (\d+) of them\?\z/, lambda do |m, _command|
        Translation.new(meaning: "Really build #{m[1]} of them?", hint: "y to go ahead; anything else cancels")
      end ],
      [ /\Abuild (span|tower) in what direction\?\z/, lambda do |m, _command|
        Translation.new(meaning: "Which way should the bridge #{m[1]} go?", hint: "a direction letter (y u g j b n)")
      end ],

      # dist.c
      [ /\ADistribution sector\?\z/, lambda do |_m, _command|
        Translation.new(meaning: "Which sector should these sectors distribute through, usually a warehouse?",
                        hint: "x,y; . or h stops this sector distributing")
      end ],

      # thre.c
      [ /\A(#{COORD}) (.+?)  (?:old threshold (\d+) new|threshold)\?\z/o, lambda do |m, _command|
        now = m[3] ? " It is #{m[3]} now." : ""
        Translation.new(meaning: "How much should #{m[1]} (#{m[2]}) keep before distributing the rest?#{now}",
                        hint: "a number; 0 turns it off")
      end ],

      # load.c: the ships or units, then what goes on them.
      [ /\A(Ship|Unit)\(s\):\z/, lambda do |m, _command|
        what = m[1] == "Ship" ? "ships" : "land units"
        Translation.new(meaning: "Which #{what}?", hint: "a number, a list like 1/2/3, or a group letter")
      end ],
      [ /\ANumber of (.+) to (load onto|unload from) (.+) at (#{COORD})\?\z/o, lambda do |m, _command|
        Translation.new(meaning: "How many #{m[1]} to #{m[2]} #{m[3]} at #{m[4]}?",
                        hint: "a number; -N loads or unloads until it holds exactly N")
      end ],
      [ /\A(Plane|Land unit)\(s\) to (load onto|unload from) (.+)\?\z/, lambda do |m, _command|
        Translation.new(meaning: "Which #{m[1].downcase}s to #{m[2]} #{m[3]}?", hint: "a number or a list like 1/2/3")
      end ],

      # atta.c and subs/attsub.c
      [ /\ASector :\z/, lambda do |_m, _command|
        Translation.new(meaning: "Which sector to attack?", hint: "x,y, like 2,0")
      end ],
      [ /\AUse (fort|ship|land|plane) support\?\z/, lambda do |m, _command|
        who = { "fort" => "forts", "ship" => "ships", "land" => "land units", "plane" => "planes" }.fetch(m[1])
        Translation.new(meaning: "Should your #{who} support this attack?", hint: "y or n")
      end ],
      [ /\ANumber of mil from (.+?)(?: at (#{COORD}))? \(max (\d+)\) :\z/o, lambda do |m, _command|
        from = m[2] ? "#{m[1]} at #{m[2]}" : m[1]
        Translation.new(meaning: "How many military from #{from} join the attack?", hint: "a number up to #{m[3]}")
      end ],
      [ /\AMove in with (.+) \((.) (\d+)%\) \[ynYNq\?\]\z/, lambda do |m, _command|
        Translation.new(meaning: "Should #{m[1]} move into the sector you attacked?",
                        hint: "y yes, n no, Y or N for its whole army, q to quit")
      end ],
      [ /\AHow many mil to move in from (#{COORD}) \((\d+) max\)\?\z/o, lambda do |m, _command|
        Translation.new(meaning: "The sector is yours. How many military from #{m[1]} should move in?",
                        hint: "a number up to #{m[2]}; an empty answer moves none")
      end ],

      # control.c: asked before a move would leave a sector with no one in it.
      [ /\ADo you really want to abandon (#{COORD}) \[yn\]\?\z/o, lambda do |m, _command|
        Translation.new(meaning: "This would leave #{m[1]} empty, and you would lose it. Go ahead?",
                        hint: "y or n")
      end ]
    ].freeze

    COMMAND_NAMES = %w[move test explore navigate march load unload].freeze

    class << self
      # Returns a Translation, or nil for a question with no rule.
      def translate(question, command: nil)
        text = question.to_s.strip
        RULES.each do |pattern, build|
          match = pattern.match(text)
          return build.call(match, command) if match
        end
        nil
      end

      private

      # The full name of the few commands whose abbreviation changes wording.
      # Empire matches by prefix, so "mov" is move; these names share no
      # prefix that would make that ambiguous.
      def full(command)
        word = command.to_s.downcase
        return nil if word.empty?

        COMMAND_NAMES.find { |name| name.start_with?(word) }
      end

      def designation(letter)
        DESIGNATIONS.fetch(letter, "a #{letter} sector")
      end
    end
  end
end
