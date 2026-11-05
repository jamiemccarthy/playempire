require "rails_helper"

RSpec.describe EmpireCommands::LineWords do
  # R-61
  describe ".split" do
    it "splits on whitespace, as Empire's parse() does" do
      expect(described_class.split("move c  2,2\t18 jj")).to eq(%w[move c 2,2 18 jj])
    end

    it "keeps a quoted name as one word and drops the quotes" do
      expect(described_class.split(%(declare war "New Sylvania"))).to eq([ "declare", "war", "New Sylvania" ])
    end

    it "joins quoted and unquoted text that touch, as Empire does" do
      expect(described_class.split(%(tel New" "Sylvania))).to eq([ "tel", "New Sylvania" ])
    end

    it "keeps an empty quoted word" do
      expect(described_class.split(%(name 12 ""))).to eq([ "name", "12", "" ])
    end

    it "reads an unclosed quote to the end of the line" do
      expect(described_class.split(%(declare war "New Syl))).to eq([ "declare", "war", "New Syl" ])
      expect(described_class.open_quote?(%(declare war "New Syl))).to be(true)
      expect(described_class.open_quote?(%(declare war "New Sylvania"))).to be(false)
    end
  end

  # R-126
  describe ".spans" do
    it "gives each word the part of the line it was typed in, quotes included" do
      line = %(decl  war "New Sylvania")

      expect(described_class.spans(line)).to eq([ [ "decl", 0...4 ], [ "war", 6...9 ], [ "New Sylvania", 10...24 ] ])
      expect(line[10...24]).to eq(%("New Sylvania"))
    end
  end
end
