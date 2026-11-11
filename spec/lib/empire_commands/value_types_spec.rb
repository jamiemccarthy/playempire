require "rails_helper"

RSpec.describe EmpireCommands::ValueTypes do
  describe "SECTOR_TYPES" do
    it "leaves out the designations only the deity can make" do
      expect(described_class::SECTOR_TYPES.keys).not_to include(".", "^", "s", "\\", "=", "~", "@")
      expect(described_class::SECTOR_TYPES).to include("j" => "light manufacturing", "c" => "capital", "!" => "headquarters")
    end
  end

  describe ".for" do
    it "gives designate's type argument the sector types" do
      expect(described_class.for("designate", { name: "type", type: :placeholder })).to eq("sector-type")
    end

    it "gives a commodity argument the commodities in any command" do
      expect(described_class.for("move", { name: "COMM", type: :placeholder })).to eq("commodity")
    end

    it "gives a choice no value type, even when one alternative has one" do
      expect(described_class.for("load", { name: "COMM", type: :choice, alternatives: %w[COMM land plane] })).to be_nil
    end

    it "leaves another command's type argument alone" do
      expect(described_class.for("bdes", { name: "type", type: :placeholder })).to be_nil
    end
  end

  describe ".catalog" do
    it "lists each value type's values in ASCII order with their names" do
      commodities = described_class.catalog["commodity"]
      expect(commodities[:match]).to eq("first-character")
      expect(commodities[:values].map { |value| value[:value] }).to eq(described_class::COMMODITIES.keys.sort)
      expect(commodities[:values]).to include({ value: "c", name: "civilians" })
    end
  end

  it "has the same commodity letters ArgumentValidator checks" do
    expect(EmpireCommands::ArgumentValidator::ITEM_LETTERS.chars).to match_array(described_class::COMMODITIES.keys)
  end
end
