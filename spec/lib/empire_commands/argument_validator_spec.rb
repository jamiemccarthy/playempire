# frozen_string_literal: true

require "rails_helper"

# R-61
RSpec.describe EmpireCommands::ArgumentValidator do
  def arg(name)
    { name: name, type: :placeholder, optional: false, repeatable: false }
  end

  def choice(*names)
    { name: names.first, type: :choice, optional: false, repeatable: false, alternatives: names }
  end

  def status(argument, word, complete: true)
    described_class.check(argument, word, complete:).first
  end

  describe "a sector" do
    it "accepts x,y, negatives included" do
      expect(status(arg("SECT"), "0,0")).to eq(:ok)
      expect(status(arg("SECT"), "-5,3")).to eq(:ok)
    end

    it "rejects a pair whose x and y differ in parity, which is no sector on the hex grid" do
      expect(status(arg("SECT"), "1,0")).to eq(:bad)
    end

    it "rejects a bare number and says what was expected" do
      expect(described_class.check(arg("SECT"), "10", complete: true))
        .to eq([ :bad, "a sector, like 0,0" ])
    end

    it "accepts a partial coordinate while it is still being typed" do
      %w[1 10 - 1, 1,- 1,1].each do |word|
        expect(status(arg("SECT"), word, complete: false)).to eq(:ok), word
      end
    end

    it "rejects a word that could never become a coordinate, even mid-typing" do
      expect(status(arg("SECT"), "c", complete: false)).to eq(:bad)
    end

    it "checks a role-prefixed sector the same way" do
      expect(status(arg("ap-SECT"), "10")).to eq(:bad)
    end
  end

  describe "a number" do
    it "accepts digits, with a decimal part for prices" do
      expect(status(arg("NUM"), "10")).to eq(:ok)
      expect(status(arg("NUM"), "2.5")).to eq(:ok)
    end

    it "rejects a coordinate, a negative, and a letter" do
      expect(status(arg("NUM"), "0,0")).to eq(:bad)
      expect(status(arg("NUM"), "-5")).to eq(:bad)
      expect(status(arg("NUM"), "c")).to eq(:bad)
    end

    it "accepts a negative for a command that gives one a meaning, such as enlist's quota" do
      expect(described_class.check(arg("NUM"), "-400", complete: true, command: "enlist").first).to eq(:ok)
      expect(described_class.check(arg("NUM"), "-", complete: false, command: "enlist").first).to eq(:ok)
      expect(described_class.check(arg("NUM"), "-c", complete: true, command: "enlist").first).to eq(:bad)
    end

    it "still rejects a negative for a command that refuses one, such as move" do
      expect(described_class.check(arg("NUM"), "-400", complete: true, command: "move").first).to eq(:bad)
    end
  end

  describe "a commodity" do
    it "accepts any word starting with an item letter, as the server reads only the first" do
      expect(status(arg("COMM"), "c")).to eq(:ok)
      expect(status(arg("COMM"), "civ")).to eq(:ok)
    end

    it "rejects a word starting with any other character, capitals included" do
      expect(status(arg("COMM"), "x")).to eq(:bad)
      expect(status(arg("COMM"), "10")).to eq(:bad)
      expect(status(arg("COMM"), "C")).to eq(:bad)
    end
  end

  describe "a choice" do
    it "accepts a word that fits any alternative" do
      expect(status(choice("PATH", "DESTINATION"), "nnh")).to eq(:ok)
      expect(status(choice("PATH", "DESTINATION"), "2,0")).to eq(:ok)
    end

    it "rejects a word that fits none, naming every alternative" do
      expect(described_class.check(choice("PATH", "DESTINATION"), "10", complete: true))
        .to eq([ :bad, "direction letters, like yujn or a sector, like 0,0" ])
    end

    it "leaves a choice unchecked when any alternative is not a checked kind" do
      expect(status(choice("SECT", "COUNTRY", "~"), "Freedonia")).to eq(:unchecked)
    end
  end

  it "leaves argument names it does not know unchecked" do
    expect(status(arg("SHIPS"), "anything")).to eq(:unchecked)
  end
end
