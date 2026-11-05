require "rails_helper"

RSpec.describe EmpireCommands::CountryNameCase do
  let(:names) { [ "Freedonia", "Snugglepup", "New Sylvania" ] }

  def correct(line, question: nil, names: self.names, broke_sanctuary: true)
    described_class.correct(line, names:, question:, broke_sanctuary:)
  end

  # R-126
  describe "a country argument typed on the command line" do
    it "respells a name typed in the wrong case" do
      expect(correct("declare hos snugglepup")).to eq("declare hos Snugglepup")
    end

    it "finds the argument through an abbreviated command" do
      expect(correct("decl w SNUGGLEPUP")).to eq("decl w Snugglepup")
    end

    it "respells the start of one name to the whole name" do
      expect(correct("relations snug")).to eq("relations Snugglepup")
    end

    it "puts a name with a space in quotes, and leaves the rest of the line as typed" do
      expect(correct(%(declare  war  "new sylvania"))).to eq(%(declare  war  "New Sylvania"))
    end

    it "covers each kind of country argument in the command forms" do
      expect(correct("report freedonia")).to eq("report Freedonia")
      expect(correct("sharebmap freedonia *")).to eq("sharebmap Freedonia *")
      expect(correct("reject reject mail freedonia")).to eq("reject reject mail Freedonia")
      expect(correct("origin freedonia")).to eq("origin Freedonia")
    end

    it "leaves a word Empire already takes, a number, a sector or a list alone" do
      expect(correct("declare hos Snugglepup")).to eq("declare hos Snugglepup")
      expect(correct("declare hos Snug")).to eq("declare hos Snug")
      expect(correct("declare hos 2")).to eq("declare hos 2")
      expect(correct("origin 2,0")).to eq("origin 2,0")
      expect(correct("report *")).to eq("report *")
    end

    it "leaves a name that matches two countries ignoring case for Empire to refuse" do
      both = [ "Snugglepup", "snugglepup" ]

      expect(correct("declare hos SNUGGLEPUP", names: both)).to eq("declare hos SNUGGLEPUP")
      expect(correct("declare hos sn", names: [ "Snugglepup", "Snark" ])).to eq("declare hos sn")
    end

    it "touches only country arguments" do
      expect(correct("move c 0,0 20 2,0", names: [ "Cat" ])).to eq("move c 0,0 20 2,0")
      expect(correct("declare freedonia freedonia")).to eq("declare freedonia Freedonia")
    end

    it "reads a choice's own words as those words, not as a country" do
      expect(correct("read yes", names: [ "Yesland" ])).to eq("read yes")
    end

    it "leaves a line with no command it can resolve alone" do
      expect(correct("zzz freedonia")).to eq("zzz freedonia")
      expect(correct("")).to eq("")
    end

    it "leaves a command a country in sanctuary can't use alone" do
      expect(correct("declare hos snugglepup", broke_sanctuary: false)).to eq("declare hos snugglepup")
    end
  end

  # R-126
  describe "an answer to a question that asks for a country" do
    it "respells the whole answer, with no quotes added" do
      expect(correct("snugglepup", question: "nation(s)? ")).to eq("Snugglepup")
      expect(correct("new sylvania", question: "Share bmap with which country? ")).to eq("New Sylvania")
    end

    it "leaves an answer to any other question as typed" do
      expect(correct("snugglepup", question: "<127.0: c 0,0> ")).to eq("snugglepup")
    end
  end
end
