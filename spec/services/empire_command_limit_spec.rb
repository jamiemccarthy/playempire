require "rails_helper"

RSpec.describe EmpireCommandLimit, type: :service do
  # R-39
  describe ".for" do
    it "finds the limit for a command written out in full" do
      expect(EmpireCommandLimit.for("announce").command).to eq("announce")
    end

    # Empire resolves a command by prefix, so an abbreviation has to land on the
    # same limit as the whole word or the limit would be bypassed by typing less.
    it "finds it for the shortest form Empire itself resolves" do
      expect(EmpireCommandLimit.for("ann").command).to eq("announce")
      expect(EmpireCommandLimit.for("ap").command).to eq("apropos")
      expect(EmpireCommandLimit.for("x").command).to eq("xdump")
      expect(EmpireCommandLimit.for("wa").command).to eq("wall")
      expect(EmpireCommandLimit.for("dec").command).to eq("declare")
    end

    # Shorter than that and Empire calls it ambiguous, so no command runs and
    # there is nothing to count.
    it "ignores a form too short for Empire to resolve" do
      expect(EmpireCommandLimit.for("a")).to be_nil
      expect(EmpireCommandLimit.for("an")).to be_nil
      expect(EmpireCommandLimit.for("w")).to be_nil
      expect(EmpireCommandLimit.for("de")).to be_nil
    end

    it "ignores the arguments after the command" do
      expect(EmpireCommandLimit.for("telegram 3 hello there").command).to eq("telegram")
    end

    it "ignores surrounding whitespace" do
      expect(EmpireCommandLimit.for("   flash 2  ").command).to eq("flash")
    end

    it "matches whatever case the player typed" do
      expect(EmpireCommandLimit.for("ANNOUNCE").command).to eq("announce")
      expect(EmpireCommandLimit.for("Tel 3").command).to eq("telegram")
    end

    it "leaves ordinary play alone" do
      %w[version move attack sail nation report explore designate].each do |line|
        expect(EmpireCommandLimit.for(line)).to be_nil, "expected #{line} to be unlimited"
      end
    end

    it "is nil for an empty line" do
      expect(EmpireCommandLimit.for("")).to be_nil
      expect(EmpireCommandLimit.for("   ")).to be_nil
      expect(EmpireCommandLimit.for(nil)).to be_nil
    end

    it "is nil for a word no command starts with" do
      expect(EmpireCommandLimit.for("announcement")).to be_nil
      expect(EmpireCommandLimit.for("zzz")).to be_nil
    end
  end

  describe "the tiers" do
    it "holds the rare and expensive commands to the strict tier" do
      %w[apropos announce name].each do |command|
        expect(EmpireCommandLimit.for(command).tier).to eq(EmpireCommandLimit::STRICT)
      end
    end

    it "holds diplomacy and bulk reads to the relaxed tier" do
      %w[telegram flash wall xdump declare].each do |command|
        expect(EmpireCommandLimit.for(command).tier).to eq(EmpireCommandLimit::RELAXED)
      end
    end

    it "holds the free maps and listings to the listing tier, however abbreviated" do
      %w[map bm cen dump shi car news sinf].each do |line|
        expect(EmpireCommandLimit.for(line).tier).to eq(EmpireCommandLimit::LISTING), "expected #{line} to be a listing"
      end
    end

    it "counts the listing tier as one allowance and the others per command" do
      expect(%w[map census dump].map { |command| EmpireCommandLimit.for(command).allowance }.uniq).to eq([ "listing" ])
      expect(EmpireCommandLimit.for("telegram").allowance).to eq("telegram")
      expect(EmpireCommandLimit.for("announce").allowance).to eq("announce")
    end

    # Each entry's minimum abbreviation comes from PrefixResolver; a command it
    # doesn't know would get none, and then nothing would match it.
    it "knows a minimum abbreviation for every limited command" do
      expect(EmpireCommandLimit::ALL.reject(&:minimum_abbreviation).map(&:command)).to be_empty
    end
  end
end
