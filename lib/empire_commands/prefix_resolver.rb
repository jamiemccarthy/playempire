# frozen_string_literal: true

require_relative "command_table"

module EmpireCommands
  # Works out which Empire command a typed word names. The whole name always
  # does; the start of a name does when no other command the player can see
  # starts the same way. Empire accepts the same abbreviations.
  #
  # A plain Ruby class with no Rails dependency.
  #
  # A player sees a command when they hold everything its permit_bits ask for.
  # What a player holds depends on their standing (.held).
  #
  # This is the one prefix rule (D-53). EmpireCommandLimit takes its minimum
  # abbreviations from .minimum_abbreviation. The gateway can't load lib/, so
  # Empire::Interceptions writes its own, and spec/gateway/interceptions_spec.rb
  # checks each one against this class.
  class PrefixResolver
    class AmbiguousError < StandardError; end

    class << self
      def resolve(prefix, **context)
        new.resolve(prefix, **context)
      end

      # The commands a player can see, after the permit-bit filter — the same
      # rule resolve() applies. Tab autocomplete and the help pane both derive
      # their vocabulary here, so one rule answers for everyone.
      def visible_commands(deity: false, sanctuary: false, active: true,
                           testing: false, has_capital: true, not_broke: true,
                           commands: CommandTable::ALL)
        bits = held(deity:, sanctuary:, active:, testing:, has_capital:, not_broke:)
        commands.select { |command| (command.permit_bits - bits).empty? }
      end

      # The length of the shortest prefix of `name` that resolves to that
      # command for a player in this context; anything shorter is ambiguous
      # or reaches a different command. Nil for a command the player can't
      # see.
      def minimum_abbreviation(name, **context)
        resolver = new
        (1..name.length).find do |length|
          resolver.resolve(name[0, length], **context)&.name == name
        rescue AmbiguousError
          false
        end
      end

      private

      # The permit bits a player in this standing holds.
      def held(deity:, sanctuary:, active:, testing:, has_capital:, not_broke:)
        bits =
          if deity then %i[GOD NORM NONVIS CAP MONEY]
          elsif active then [ :NORM, :NONVIS, (:CAP if has_capital), (:MONEY if not_broke) ].compact
          elsif sanctuary then %i[SANCT NONVIS]
          else []
          end
        bits + [ :EXEC, (:TESTING if testing) ].compact
      end
    end

    # prefix    — the typed string (case-insensitive)
    # deity:    — true if the player is a deity (STAT_GOD)
    # sanctuary:— true if the player is in sanctuary (STAT_SANCT)
    # active:   — true if the player is active (STAT_ACTIVE); default
    # testing:  — true if running the test suite
    # has_capital: — true if the player has a capital sector
    # not_broke:   — true if the player has money
    # commands: — override the command list (for testing)
    def resolve(prefix, deity: false, sanctuary: false, active: true,
                testing: false, has_capital: true, not_broke: true,
                commands: CommandTable::ALL)
      return nil if prefix.nil? || prefix.strip.empty?

      visible = self.class.visible_commands(deity:, sanctuary:, active:,
                                            testing:, has_capital:, not_broke:,
                                            commands:)

      typed = prefix.downcase
      candidates = visible.select { |command| command.name.downcase.start_with?(typed) }
      whole = candidates.find { |command| command.name.downcase == typed }
      return whole if whole
      return candidates.first if candidates.size < 2

      raise AmbiguousError, "Ambiguous prefix #{prefix.inspect}: matches #{candidates.map(&:name).join(", ")}"
    end
  end
end
