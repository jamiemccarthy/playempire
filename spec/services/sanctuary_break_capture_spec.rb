require "rails_helper"

# R-36
RSpec.describe SanctuaryBreakCapture do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let(:country) { FactoryBot.create(:country, game: game, name: "Freedonia") }

  before { country }

  def batch_line(text) = { kind: "data", runs: [ { text: text, highlight: false } ] }

  describe ".observe" do
    it "stamps broke_sanctuary_at when the server confirms the break" do
      payload = { kind: "batch", lines: [
        batch_line("0,0 is no longer a sanctuary."),
        batch_line("2,0 is no longer a sanctuary.")
      ] }

      SanctuaryBreakCapture.observe(game: "alpha", country: "Freedonia", payload: payload)

      expect(country.reload.broke_sanctuary_at).to be_present
    end

    it "ignores ordinary output that never mentions sanctuary" do
      payload = { kind: "batch", lines: [ batch_line("Wolfpack Empire 4.4.1") ] }

      SanctuaryBreakCapture.observe(game: "alpha", country: "Freedonia", payload: payload)

      expect(country.reload.broke_sanctuary_at).to be_nil
    end

    it "ignores payloads that are not a command batch" do
      SanctuaryBreakCapture.observe(game: "alpha", country: "Freedonia",
                                    payload: { kind: "flash", text: "0,0 is no longer a sanctuary." })

      expect(country.reload.broke_sanctuary_at).to be_nil
    end

    it "does not restamp once it is already set" do
      first = 1.day.ago
      country.update!(broke_sanctuary_at: first)
      payload = { kind: "batch", lines: [ batch_line("0,0 is no longer a sanctuary.") ] }

      SanctuaryBreakCapture.observe(game: "alpha", country: "Freedonia", payload: payload)

      expect(country.reload.broke_sanctuary_at).to be_within(1.second).of(first)
    end

    it "does nothing when the game or country is not one it knows" do
      payload = { kind: "batch", lines: [ batch_line("0,0 is no longer a sanctuary.") ] }

      expect {
        SanctuaryBreakCapture.observe(game: "nope", country: "Nobody", payload: payload)
      }.not_to raise_error
    end
  end
end
