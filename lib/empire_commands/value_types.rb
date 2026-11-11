# frozen_string_literal: true

require_relative "prompt_translator"

module EmpireCommands
  # The fixed sets of words some arguments take, with what each word means,
  # so the play page can list them as the player types (the context line
  # above the command field). A plain Ruby module with no Rails dependency.
  #
  # Each value type says how Empire matches a typed word against its values:
  #   "single-character" — the word is exactly one value (sct_typematch in
  #                        src/lib/common/type.c)
  #   "first-character"  — the word's first character is the value, so "civ"
  #                        is civilians (item_by_name in src/lib/common/type.c)
  module ValueTypes
    # Designations Empire refuses a player's `designate`: the ones sect.config
    # flags (deity) and wasteland, which desi.c refuses separately.
    DEITY_DESIGNATIONS = %w[. ^ s \\ = ~ @].freeze

    SECTOR_TYPES = PromptTranslator::DESIGNATIONS.except(*DEITY_DESIGNATIONS).freeze

    # Item letters and names, in empserver's item table order
    # (src/lib/global/item.config).
    COMMODITIES = {
      "c" => "civilians", "m" => "military", "s" => "shells", "g" => "guns",
      "p" => "petrol", "i" => "iron ore", "d" => "dust (gold)", "b" => "bars of gold",
      "f" => "food", "o" => "oil", "l" => "light products", "h" => "heavy products",
      "u" => "unfree workers", "r" => "radioactive materials"
    }.freeze

    # Each value type's matching rule and values, the values in ASCII order.
    ALL = {
      "sector-type" => { match: "single-character", values: SECTOR_TYPES },
      "commodity" => { match: "first-character", values: COMMODITIES }
    }.freeze

    # A command's own meaning for an argument whose name means different
    # things in different commands ("type").
    BY_COMMAND = {
      [ "designate", "type" ] => "sector-type"
    }.freeze

    # Argument names with one meaning everywhere.
    BY_NAME = {
      "COMM" => "commodity",
      "COM" => "commodity"
    }.freeze

    # The value type of one argument of a command, or nil. Only a single
    # placeholder has one: a choice like <COMM|"land"|"plane"> takes words
    # outside any one list.
    def self.for(command_name, arg)
      return nil unless arg[:type].to_s == "placeholder"

      BY_COMMAND[[ command_name, arg[:name] ]] || BY_NAME[arg[:name]]
    end

    # The value types as the page's catalog carries them.
    def self.catalog
      ALL.transform_values do |type|
        {
          match: type[:match],
          values: type[:values].sort_by { |value, _| value }.map { |value, name| { value: value, name: name } }
        }
      end
    end
  end
end
