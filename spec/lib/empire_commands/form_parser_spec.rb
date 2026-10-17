# frozen_string_literal: true

require "rails_helper"

require_relative "../../../lib/empire_commands/form_parser"
require_relative "../../../lib/empire_commands/command_table"

RSpec.describe EmpireCommands::FormParser do
  # A command's form as Empire's own table has it.
  def form_of(name) = EmpireCommands::CommandTable::ALL.find { |command| command.name == name }.form

  describe ".parse" do
    it "extracts the command name as the first word" do
      result = described_class.parse("move <COMM> <SECT> <NUM> <PATH|DESTINATION>")
      expect(result.name).to eq("move")
    end

    it "returns an empty arguments array for a no-argument command" do
      result = described_class.parse("announce")
      expect(result.arguments).to eq([])
    end

    describe "basic required placeholders" do
      let(:result) { described_class.parse("move <COMM> <SECT> <NUM> <PATH|DESTINATION>") }

      it "parses four arguments" do
        expect(result.arguments.length).to eq(4)
      end

      it "marks them as required and non-repeatable" do
        result.arguments.first(3).each do |arg|
          expect(arg[:optional]).to be(false)
          expect(arg[:repeatable]).to be(false)
        end
      end

      it "parses COMM as a placeholder" do
        expect(result.arguments[0]).to include(
          name: "COMM", type: :placeholder, optional: false, repeatable: false
        )
      end

      it "parses PATH|DESTINATION as a choice" do
        expect(result.arguments[3]).to include(
          name: "PATH", type: :choice
        )
        expect(result.arguments[3][:alternatives]).to eq(%w[PATH DESTINATION])
      end
    end

    describe "optional arguments" do
      let(:result) { described_class.parse("accept  [as-COUNTRY]") }

      it "parses one argument" do
        expect(result.arguments.length).to eq(1)
      end

      it "marks it as optional" do
        expect(result.arguments[0][:optional]).to be(true)
      end

      it "preserves the name as-is (no angle brackets means literal)" do
        expect(result.arguments[0][:name]).to eq("as-COUNTRY")
        expect(result.arguments[0][:type]).to eq(:literal)
      end
    end

    describe "mixed required and optional arguments" do
      let(:result) do
        described_class.parse(form_of("assault"))
      end

      it "parses six arguments" do
        expect(result.arguments.length).to eq(6)
      end

      it "marks the first two as required" do
        expect(result.arguments[0]).to include(name: "to-SECT", optional: false)
        expect(result.arguments[1]).to include(name: "from-SHIP", optional: false)
      end

      it "marks the last four as optional" do
        result.arguments[2..].each do |arg|
          expect(arg[:optional]).to be(true)
        end
      end

      it "preserves the ? suffix in the name" do
        expect(result.arguments[2][:name]).to eq("forts?")
        expect(result.arguments[3][:name]).to eq("ships?")
      end
    end

    describe "repeatable arguments" do
      let(:result) { described_class.parse("telegram <NATS>...") }

      it "parses one argument" do
        expect(result.arguments.length).to eq(1)
      end

      it "marks it as repeatable" do
        expect(result.arguments[0][:repeatable]).to be(true)
      end

      it "marks it as required" do
        expect(result.arguments[0][:optional]).to be(false)
      end
    end

    describe "literal choices in optional brackets" do
      let(:result) { described_class.parse(form_of("toggle")) }

      it "parses two arguments" do
        expect(result.arguments.length).to eq(2)
      end

      it "parses the first as a choice of six alternatives" do
        expect(result.arguments[0][:type]).to eq(:choice)
        expect(result.arguments[0][:alternatives]).to eq(
          %w[inform flash beep coastwatch sonar techlists]
        )
        expect(result.arguments[0][:optional]).to be(true)
      end

      it "parses the second as a choice of on/off" do
        expect(result.arguments[1][:type]).to eq(:choice)
        expect(result.arguments[1][:alternatives]).to eq(%w[on off])
        expect(result.arguments[1][:optional]).to be(true)
      end
    end

    describe "quoted literals in choices" do
      let(:result) { described_class.parse(form_of("show")) }

      it "parses three arguments" do
        expect(result.arguments.length).to eq(3)
      end

      it "strips quotes from the alternatives" do
        expect(result.arguments[1][:type]).to eq(:choice)
        expect(result.arguments[1][:alternatives]).to eq(%w[build stats cap])
      end

      it "marks tech as optional" do
        expect(result.arguments[2]).to include(name: "tech", optional: true)
      end
    end

    describe "multi-line form (show)" do
      let(:result) { described_class.parse(form_of("show")) }

      it "is what the command table has for show" do
        expect(form_of("show").lines.size).to be > 1
      end

      it "extracts the command name from the first line" do
        expect(result.name).to eq("show")
      end

      it "parses only the first line's arguments" do
        expect(result.arguments.length).to eq(3)
      end
    end

    describe "repeatable optional group" do
      let(:result) do
        described_class.parse(form_of("edit"))
      end

      it "marks both KEY and VALUE as optional and repeatable" do
        key, value = result.arguments.last(2)
        expect(key[:name]).to eq("KEY")
        expect(key[:optional]).to be(true)
        expect(key[:repeatable]).to be(true)
        expect(value[:name]).to eq("VALUE")
        expect(value[:optional]).to be(true)
        expect(value[:repeatable]).to be(true)
      end
    end

    describe "literal keywords outside brackets" do
      let(:result) { described_class.parse(form_of("bomb")) }

      it "parses pin|strat as a choice of literals" do
        expect(result.arguments[2][:type]).to eq(:choice)
        expect(result.arguments[2][:alternatives]).to eq(%w[pin strat])
      end
    end

    # R-59
    describe "parsing all 183 forms from the command table" do
      it "parses every form without raising" do
        EmpireCommands::CommandTable::ALL.each do |cmd|
          expect { described_class.parse(cmd.form) }.not_to raise_error
        end
      end

      it "extracts a non-empty name for every command" do
        EmpireCommands::CommandTable::ALL.each do |cmd|
          result = described_class.parse(cmd.form)
          expect(result.name).to eq(cmd.name)
        end
      end
    end
  end
end
