require "rails_helper"

# R-35
RSpec.describe ScrollbackCapture do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let(:country) { FactoryBot.create(:country, game: game, name: "Freedonia") }

  def recent_for(country) = Scrollback.find_by(country: country)&.recent

  before { country }

  describe ".append" do
    it "records a batch as one line per line of output" do
      payload = { kind: "batch", lines: [
        { kind: "data", runs: [ { text: "Wolfpack ", highlight: false }, { text: "Empire", highlight: true } ] },
        { kind: "data", runs: [ { text: "second line", highlight: false } ] }
      ] }

      ScrollbackCapture.append(game: "alpha", country: "Freedonia", payload: payload)

      expect(recent_for(country)).to eq("Wolfpack Empire\nsecond line\n")
    end

    it "records an echo with the same '> ' marker the transcript shows" do
      ScrollbackCapture.append(game: "alpha", country: "Freedonia", payload: { kind: "echo", text: "census" })

      expect(recent_for(country)).to eq("> census\n")
    end

    it "records an answer on its question's line, as a terminal shows it" do
      ScrollbackCapture.append(game: "alpha", country: "Freedonia",
                                payload: { kind: "answer", question: "<127.0: c 0,0> ", text: "h" })

      expect(recent_for(country)).to eq("<127.0: c 0,0> h\n")
    end

    it "records a message's text" do
      ScrollbackCapture.append(game: "alpha", country: "Freedonia",
                                payload: { kind: "flash", text: "war declared" })

      expect(recent_for(country)).to eq("war declared\n")
    end

    it "records an inform's text" do
      ScrollbackCapture.append(game: "alpha", country: "Freedonia",
                                payload: { kind: "inform", text: "You have a new telegram" })

      expect(recent_for(country)).to eq("You have a new telegram\n")
    end

    it "records the text of an exit" do
      ScrollbackCapture.append(game: "alpha", country: "Freedonia",
                                payload: { kind: "exit", text: "Bye" })

      expect(recent_for(country)).to eq("Bye\n")
    end

    it "records the text of a refusal" do
      ScrollbackCapture.append(game: "alpha", country: "Freedonia",
                                payload: { kind: "refused", reason: "busy", text: "Try again later" })

      expect(recent_for(country)).to eq("Try again later\n")
    end

    it "falls back to detail when a message has no text" do
      ScrollbackCapture.append(game: "alpha", country: "Freedonia",
                                payload: { kind: "exit", detail: "connection closed" })

      expect(recent_for(country)).to eq("connection closed\n")
    end

    it "appends onto what is already there" do
      ScrollbackCapture.append(game: "alpha", country: "Freedonia", payload: { kind: "echo", text: "one" })
      ScrollbackCapture.append(game: "alpha", country: "Freedonia", payload: { kind: "echo", text: "two" })

      expect(recent_for(country)).to eq("> one\n> two\n")
    end

    it "does nothing when the game or country is not one it knows" do
      expect {
        ScrollbackCapture.append(game: "nope", country: "Nobody", payload: { kind: "echo", text: "x" })
      }.not_to change(Scrollback, :count)
    end

    it "does nothing for a payload with no text at all" do
      expect {
        ScrollbackCapture.append(game: "alpha", country: "Freedonia", payload: { kind: "exit" })
      }.not_to change(Scrollback, :count)
    end
  end
end
