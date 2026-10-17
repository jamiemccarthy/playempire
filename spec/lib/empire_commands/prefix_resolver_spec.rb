# frozen_string_literal: true

require "rails_helper"

require_relative "../../../lib/empire_commands/prefix_resolver"
require_relative "../../../lib/empire_commands/command_table"

# R-58
RSpec.describe EmpireCommands::PrefixResolver do
  describe ".resolve" do
    describe "basic prefix matching" do
      it "resolves 'x' to xdump" do
        result = described_class.resolve("x")
        expect(result.name).to eq("xdump")
      end

      it "resolves 'mov' to move" do
        result = described_class.resolve("mov")
        expect(result.name).to eq("move")
      end

      it "resolves 'ann' to announce" do
        result = described_class.resolve("ann")
        expect(result.name).to eq("announce")
      end

      it "resolves the full command name" do
        result = described_class.resolve("move")
        expect(result.name).to eq("move")
      end

      it "resolves 'ap' to apropos" do
        result = described_class.resolve("ap")
        expect(result.name).to eq("apropos")
      end

      it "resolves 'tel' to telegram" do
        result = described_class.resolve("tel")
        expect(result.name).to eq("telegram")
      end

      it "resolves 'wa' to wall" do
        result = described_class.resolve("wa")
        expect(result.name).to eq("wall")
      end
    end

    describe "case insensitivity" do
      it "resolves uppercase prefixes" do
        result = described_class.resolve("MOVE")
        expect(result.name).to eq("move")
      end

      it "resolves mixed-case prefixes" do
        result = described_class.resolve("XdU")
        expect(result.name).to eq("xdump")
      end
    end

    describe "no match" do
      it "returns nil for a prefix that matches nothing" do
        result = described_class.resolve("zzz")
        expect(result).to be_nil
      end

      it "returns nil for an empty string" do
        expect(described_class.resolve("")).to be_nil
      end

      it "returns nil for nil" do
        expect(described_class.resolve(nil)).to be_nil
      end
    end

    describe "ambiguous prefixes" do
      it "raises AmbiguousError for 'a' (accept, add, announce, etc.)" do
        expect { described_class.resolve("a") }.to raise_error(
          EmpireCommands::PrefixResolver::AmbiguousError, /accept/
        )
      end

      it "raises AmbiguousError for 'l' (land, launch, lbmap, etc.)" do
        expect { described_class.resolve("l") }.to raise_error(
          EmpireCommands::PrefixResolver::AmbiguousError
        )
      end
    end

    describe "deity visibility" do
      let(:god_only_command) do
        EmpireCommands::CommandTable::ALL.find { |c| c.permit_bits == [ :GOD ] }
      end

      it "hides GOD commands from non-deity players" do
        prefix = god_only_command.name[0, 3]
        result = described_class.resolve(prefix, deity: false)
        # The prefix might match another command, but it must NOT match the
        # GOD-only command.
        expect(result&.name).not_to eq(god_only_command.name) if result
      end

      it "shows GOD commands to deities" do
        prefix = god_only_command.name[0, 3]
        result = described_class.resolve(prefix, deity: true)
        expect(result).not_to be_nil
      end

      it "resolves 'ad' to add for a deity but not for a player" do
        deity_result = described_class.resolve("ad", deity: true)
        expect(deity_result.name).to eq("add")

        player_result = described_class.resolve("ad", deity: false)
        expect(player_result&.name).not_to eq("add")
      end
    end

    describe "sanctuary visibility" do
      it "shows SANCT commands to sanctuary countries" do
        # 'break' has SANCT permit
        result = described_class.resolve("br", sanctuary: true, active: false)
        expect(result.name).to eq("break")
      end

      it "hides SANCT commands from active countries" do
        # 'break' requires SANCT, which active countries don't have
        result = described_class.resolve("br", active: true, sanctuary: false)
        expect(result&.name).not_to eq("break")
      end

      it "hides NORM commands from sanctuary countries" do
        # 'move' requires NORM, which sanctuary countries don't have
        result = described_class.resolve("mov", sanctuary: true, active: false)
        expect(result).to be_nil
      end
    end

    describe "testing visibility" do
      it "hides TESTING commands from non-testing players" do
        result = described_class.resolve("__c", testing: false)
        expect(result).to be_nil
      end

      it "shows TESTING commands in testing mode" do
        result = described_class.resolve("__c", testing: true)
        expect(result.name).to eq("__cmd")
      end
    end

    describe "visitor visibility" do
      it "shows only commands with no permit requirements to visitors" do
        # A visitor has only EXEC. Commands with permit=0 are visible.
        # 'announce' has permit=0.
        result = described_class.resolve("ann", deity: false, sanctuary: false, active: false)
        expect(result.name).to eq("announce")
      end

      it "hides NORM commands from visitors" do
        result = described_class.resolve("mov", deity: false, sanctuary: false, active: false)
        expect(result).to be_nil
      end
    end

    describe "capital and money requirements" do
      it "hides commands requiring CAP when the player has no capital" do
        # 'move' requires NORM + CAP. Without CAP, it should not resolve.
        result = described_class.resolve("mov", active: true, has_capital: false)
        expect(result).to be_nil
      end

      it "hides commands requiring MONEY when the player is broke" do
        # 'demobilize' requires NORM + MONEY + CAP
        result = described_class.resolve("dem", active: true, not_broke: false)
        expect(result&.name).not_to eq("demobilize")
      end
    end

    describe "consistency with EmpireCommandLimit abbreviations" do
      # The seven rate-limited commands and their minimum abbreviation
      # lengths, as encoded in app/services/empire_command_limit.rb.
      {
        "apropos" => "ap",
        "announce" => "ann",
        "name" => "nam",
        "telegram" => "tel",
        "flash" => "fla",
        "wall" => "wa",
        "xdump" => "x"
      }.each do |command, prefix|
        it "resolves #{prefix.inspect} to #{command.inspect}" do
          result = described_class.resolve(prefix)
          expect(result.name).to eq(command)
        end
      end
    end
  end

  describe ".visible_commands" do
    let(:god_only_command) do
      EmpireCommands::CommandTable::ALL.find { |c| c.permit_bits == [ :GOD ] }
    end

    it "lists move for an active player but not a sanctuary one" do
      active = described_class.visible_commands(deity: false, sanctuary: false, active: true)
      expect(active.map(&:name)).to include("move")

      sanctuary = described_class.visible_commands(deity: false, sanctuary: true, active: false)
      expect(sanctuary.map(&:name)).not_to include("move")
    end

    it "excludes deity commands for a player and shows them to a deity" do
      player = described_class.visible_commands(deity: false, active: true)
      expect(player.map(&:name)).not_to include(god_only_command.name)

      deity = described_class.visible_commands(deity: true)
      expect(deity.map(&:name)).to include(god_only_command.name)
    end

    it "is the same list resolve() matches against" do
      visible = described_class.visible_commands(deity: false, sanctuary: false, active: true)
      resolved = described_class.resolve("mov", deity: false, sanctuary: false, active: true)
      expect(visible.map(&:name)).to include(resolved.name)
    end
  end

  describe ".minimum_abbreviation" do
    it "is the length of the shortest prefix that resolves to the command" do
      # "i" is ambiguous between improve and info; "in" reaches info.
      expect(described_class.minimum_abbreviation("info")).to eq(2)
      expect(described_class.minimum_abbreviation("xdump")).to eq(1)
    end

    it "counts only the commands the player can see" do
      # For a deity "e" is ambiguous between echo and edit; a player can't see edit.
      expect(described_class.minimum_abbreviation("edit", deity: true)).to eq(2)
      expect(described_class.minimum_abbreviation("edit")).to be_nil
    end
  end
end
