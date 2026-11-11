# frozen_string_literal: true

require_relative "value_types"

module EmpireCommands
  # Checks one typed word against the argument it fills, by the rules the
  # Empire server itself applies to that kind of argument. A plain Ruby class
  # with no Rails dependency.
  #
  # Only argument names with one fixed meaning across the command table are
  # checked; anything else comes back :unchecked rather than guessed at. A
  # word the player is still typing (no space after it yet) is checked only
  # for whether it could still become valid, so "1" on its way to "1,1" is
  # not flagged.
  #
  # Returns [status, problem]: status is :ok, :bad, or :unchecked, and
  # problem is a short phrase saying what was expected, set only when :bad.
  class ArgumentValidator
    # The letter of each item in empserver's item table. `item_by_name`
    # matches on the first character alone and is case-sensitive, so "civ"
    # and "c" are both civilians and "C" is nothing.
    ITEM_LETTERS = ValueTypes::COMMODITIES.keys.join

    # sarg_xy: two integers joined by a comma, negatives allowed.
    SECTOR = /\A(-?\d+),(-?\d+)\z/
    SECTOR_SO_FAR = /\A-?\d*(,-?\d*)?\z/

    # onearg reads with atoi and sell's price with atof, so digits with an
    # optional decimal part. A negative amount fails in move and most others.
    NUMBER = /\A\d+(\.\d+)?\z/
    NUMBER_SO_FAR = /\A\d*(\.\d*)?\z/
    SIGNED_NUMBER = /\A-?\d+(\.\d+)?\z/
    SIGNED_NUMBER_SO_FAR = /\A-?\d*(\.\d*)?\z/

    # The commands whose number means something when negative, in empserver's
    # src/lib/commands: enlist sets a quota (enli.c); demobilize and the
    # load, unload and tend family leave that many behind (demo.c,
    # move_amount in load.c, tend.c); sell asks for that many (sell.c); the
    # deity's give takes away (give.c), and setsector and setresource take
    # any value.
    SIGNED_NUMBER_COMMANDS = %w[
      demobilize enlist give lload load ltend lunload sell setresource setsector tend unload
    ].freeze

    # Direction letters and the path commands' own letters (v, m, and so on)
    # vary by command, so a path is checked only for being letters. ASCII
    # letters only: a case-insensitive [a-z] would also take the Kelvin sign.
    PATH = /\A[a-zA-Z]+\z/

    # What each checked kind of argument expects, as the pane words it.
    EXPECTED = {
      sector: "a sector, like 0,0",
      number: "a number",
      commodity: "a commodity letter, like c or m",
      path: "direction letters, like yujn"
    }.freeze

    KINDS = {
      "SECT" => :sector,
      "SECTOR" => :sector,
      "DESTINATION" => :sector,
      "NUM" => :number,
      "NUMBER" => :number,
      "COMM" => :commodity,
      "COM" => :commodity,
      "PATH" => :path
    }.freeze

    class << self
      # arg is one argument hash from FormParser; word is what the player
      # typed in its position; complete is false while it is still being typed;
      # command is the full command name, which decides whether a number may
      # be negative.
      def check(arg, word, complete:, command: nil)
        names = arg[:type] == :choice ? arg[:alternatives] : [ arg[:name] ]
        kinds = names.map { |name| KINDS[base_name(name)] }
        return [ :unchecked, nil ] if kinds.any?(&:nil?)

        signed = SIGNED_NUMBER_COMMANDS.include?(command)
        return [ :ok, nil ] if kinds.any? { |kind| fits?(kind, word, complete:, signed:) }

        [ :bad, kinds.uniq.map { |kind| EXPECTED[kind] }.join(" or ") ]
      end

      private

      # "ap-SECT" is a SECT with a role; "name?" is a yes/no flag.
      def base_name(name)
        name.to_s.sub(/\A.*-/, "").delete_suffix("?")
      end

      def fits?(kind, word, complete:, signed: false)
        case kind
        when :sector
          complete ? sector?(word) : word.match?(SECTOR_SO_FAR)
        when :number
          if signed
            word.match?(complete ? SIGNED_NUMBER : SIGNED_NUMBER_SO_FAR)
          else
            word.match?(complete ? NUMBER : NUMBER_SO_FAR)
          end
        when :commodity
          !word.empty? && ITEM_LETTERS.include?(word[0])
        when :path
          word.match?(PATH)
        end
      end

      # sarg_xy also rejects a pair whose x and y differ in parity: on
      # Empire's hex grid those sectors do not exist.
      def sector?(word)
        match = word.match(SECTOR)
        match && (match[1].to_i + match[2].to_i).even?
      end
    end
  end
end
