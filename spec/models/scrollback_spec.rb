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

    it "does nothing for blank text" do
      Scrollback.append!(country: country, text: "")

      expect(Scrollback.find_by(country: country)).to be_nil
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
