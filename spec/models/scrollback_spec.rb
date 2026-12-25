require "rails_helper"

RSpec.describe Scrollback, type: :model do
  let(:country) { FactoryBot.create(:country) }

  describe ".append!" do
    it "creates the row on first use" do
      Scrollback.append!(country: country, text: "hello\n")

      expect(Scrollback.find_by(country: country).recent).to eq("hello\n")
    end

    it "appends to an existing row rather than replacing it" do
      Scrollback.append!(country: country, text: "one\n")
      Scrollback.append!(country: country, text: "two\n")

      expect(Scrollback.find_by(country: country).recent).to eq("one\ntwo\n")
    end

    it "appends to the row another request created first" do
      Scrollback.append!(country: country, text: "one\n")
      allow(Scrollback).to receive(:find_by).and_return(nil)

      expect(Scrollback.append!(country: country, text: "two\n")).to eq(4...8)
      expect(Scrollback.sole.recent).to eq("one\ntwo\n")
    end

    it "does nothing for blank text" do
      Scrollback.append!(country: country, text: "")

      expect(Scrollback.find_by(country: country)).to be_nil
    end
  end

  # R-138
  describe "positions" do
    it "runs each append from where the one before it ended, across a sweep, counting bytes" do
      first = Scrollback.append!(country: country, text: "café\n")
      Scrollback.find_by(country: country).sweep!
      second = Scrollback.append!(country: country, text: "two\n")

      row = Scrollback.find_by(country: country)
      expect(first).to eq(0...6)
      expect(second).to eq(6...10)
      expect(row.position).to eq(10)
    end

    it "gives the text after a position, from the archive or since the last sweep" do
      first = Scrollback.append!(country: country, text: "café\n")
      second = Scrollback.append!(country: country, text: "two\n")
      Scrollback.find_by(country: country).sweep!
      third = Scrollback.append!(country: country, text: "three\n")

      row = Scrollback.find_by(country: country)
      expect(row.text_after(0)).to eq("café\ntwo\nthree\n")
      expect(row.text_after(first.end)).to eq("two\nthree\n")
      expect(row.text_after(second.end)).to eq("three\n")
      expect(row.text_after(third.end)).to eq("")
      expect(row.text_after(4)).to be_valid_encoding
    end

    it "saves the same text twice when it is sent twice in one request" do
      Scrollback.cache do
        expect(Scrollback.append!(country: country, text: "x\n")).to eq(0...2)
        expect(Scrollback.append!(country: country, text: "x\n")).to eq(2...4)
      end

      expect(Scrollback.find_by(country: country).recent).to eq("x\nx\n")
    end
  end

  describe "#full_text" do
    it "is empty when nothing has been captured" do
      row = Scrollback.create!(country: country)

      expect(row.full_text).to eq("")
    end

    it "combines the gzipped archive with whatever has not been swept yet" do
      row = Scrollback.create!(country: country, archive: Scrollback.gzip("old\n"), recent: "new\n")

      expect(row.full_text).to eq("old\nnew\n")
    end
  end

  # R-35
  describe "#due_for_sweep?" do
    it "is false under the threshold" do
      row = Scrollback.create!(country: country, recent: "x" * 10)

      expect(row.due_for_sweep?).to be false
    end

    it "is true once recent grows past the threshold" do
      row = Scrollback.create!(country: country, recent: "x" * (Scrollback::SWEEP_THRESHOLD + 1))

      expect(row.due_for_sweep?).to be true
    end
  end

  # R-35
  describe "#sweep!" do
    it "moves recent into the gzipped archive and empties recent" do
      row = Scrollback.create!(country: country, archive: Scrollback.gzip("old\n"), recent: "new\n")

      row.sweep!

      expect(Scrollback.gunzip(row.archive)).to eq("old\nnew\n")
      expect(row.recent).to eq("")
    end

    it "starts an archive from nothing when there was none yet" do
      row = Scrollback.create!(country: country, recent: "first\n")

      row.sweep!

      expect(Scrollback.gunzip(row.archive)).to eq("first\n")
    end
  end

  describe ".gzip / .gunzip" do
    it "round-trips text" do
      expect(Scrollback.gunzip(Scrollback.gzip("round trip\n"))).to eq("round trip\n")
    end

    it "treats a blank blob as empty text" do
      expect(Scrollback.gunzip(nil)).to eq("")
    end
  end
end
