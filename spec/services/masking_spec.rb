require "rails_helper"

# R-47
RSpec.describe Masking, type: :service do
  before do
    # The lists come from the database now; populate replacements and a
    # serious word for these tests to mask against.
    Word.create!(kind: :replaceable, word: "damn")
    Word.create!(kind: :serious, word: "bastard")
  end

  describe ".mask" do
    it "replaces a replaceable word with Xs of the same length" do
      expect(described_class.mask("really damn now")).to eq("really XXXX now")
    end

    it "matches case-insensitively" do
      expect(described_class.mask("DAMN")).to eq("XXXX")
    end

    it "does not mask inside a longer word" do
      expect(described_class.mask("damnation")).to eq("damnation")
    end

    it "drops the replaceable list when the reader's switch is off" do
      expect(described_class.mask("really damn now", mask_words: false))
        .to eq("really damn now")
    end

    it "masks the serious list regardless of the reader's switch" do
      expect(described_class.mask("a bastard you say", mask_words: false))
        .to eq("a XXXXXXX you say")
    end

    it "passes through text when there is nothing to mask" do
      expect(described_class.mask("plain sailing")).to eq("plain sailing")
    end
  end

  describe ".listed_prefix?" do
    it "finds a word from either list at the start of a word, whatever follows it" do
      expect(described_class.listed_prefix?("damn2")).to be(true)
      expect(described_class.listed_prefix?("the-BASTARDS")).to be(true)
    end

    it "doesn't find one inside or at the end of a longer word" do
      expect(described_class.listed_prefix?("goddamn")).to be(false)
      expect(described_class.listed_prefix?("plain sailing")).to be(false)
    end
  end

  describe ".serious_matches" do
    it "returns the serious words present, once each" do
      expect(described_class.serious_matches("no wait BASTARD bastardo"))
        .to eq([ "bastard" ])
    end

    it "is empty when there are none" do
      Word.destroy_all
      expect(described_class.serious_matches("just the usual banter")).to eq([])
    end
  end
end
