require "rails_helper"

# The context line above the command field, which only the browser works out
# (commandContext in app/javascript/command_line_help.js). Runs under Node,
# as CI's runners have it.
RSpec.describe "commandContext" do
  def context_for(lines, sanctuary: false)
    cases = lines.map { |line| { line: line, sanctuary: sanctuary } }
    answers = CommandLineHelpJs.run("commandContext", catalog: CommandHelpCatalog.current, cases: cases)
    lines.zip(answers).to_h
  end

  # R-133
  describe "what the line shows as the player types" do
    let(:designations) { EmpireCommands::ValueTypes::SECTOR_TYPES.keys.sort.join(" ") }
    let(:commodities) { EmpireCommands::ValueTypes::COMMODITIES.keys.sort.join(" ") }

    it "is blank with nothing typed" do
      expect(context_for([ "", "   " ]).values).to eq([ "", "" ])
    end

    it "lists the commands a partial word could become, in name order" do
      expect(context_for([ "de" ])["de"]).to eq("declare deliver demobilize designate")
    end

    it "lists only the commands the country can use in sanctuary" do
      expect(context_for([ "de", "b" ], sanctuary: true)).to eq("de" => "", "b" => "break bye")
    end

    it "shows the form of the one command the word names" do
      expect(context_for([ "des", "  DES" ]).values).to all(eq("designate <SECTS> <type>"))
    end

    it "is blank while an argument with no fixed set of values is current" do
      expect(context_for([ "des ", "des 0,0", "move c ", "zzz" ]).values).to all(eq(""))
    end

    it "lists the designations a player can designate, in ASCII order, once the designation is current" do
      expect(context_for([ "des 0,0 " ])["des 0,0 "]).to eq(designations)
      expect(designations).to start_with("! # % ) * + - a b")
      expect(designations).not_to include("^", "~", "@", "=")
    end

    it "names the designation the typed letter is" do
      expect(context_for([ "des 0,0 j" ])["des 0,0 j"]).to eq("j light manufacturing")
    end

    it "keeps listing the designations while the typed word names none" do
      expect(context_for([ "des 0,0 jx", "des 0,0 ." ]).values).to all(eq(designations))
    end

    it "matches a commodity on its first letter, as Empire does" do
      expect(context_for([ "move ", "move c", "move civ" ])).to eq(
        "move " => commodities, "move c" => "c civilians", "move civ" => "c civilians"
      )
    end

    it "is blank once a typed word can't be what its argument needs" do
      expect(context_for([ "move C" ])["move C"]).to eq("")
    end
  end
end
