require "rails_helper"

# R-37
RSpec.describe CommandJournal, type: :service do
  let(:game) { FactoryBot.create(:game, name: "alpha", turn: 5) }
  let(:country) { FactoryBot.create(:country, game: game, name: "Freedonia") }
  let(:issued_at) { Time.utc(2026, 9, 23, 12, 0, 0) }
  let(:output) { [ { kind: "data", runs: [ { text: "ok", highlight: false } ] } ] }

  it "persists a command stamped with the game's current turn" do
    record = described_class.record(
      game: game.name, country: country.name, sequence: 1,
      issued_at: issued_at, command: "move 5 5", output: output
    )

    expect(record).to be_persisted
    expect(record.game).to eq(game)
    expect(record.country).to eq(country)
    expect(record.turn).to eq(5)
    expect(record.issued_at).to eq(issued_at)
    expect(record.command?).to be(true)
    expect(record.parsed_output).to eq(JSON.parse(JSON.generate(output)))
  end

  it "records each serious word in the command for moderation, and none for other words" do
    Word.create!(kind: :serious, word: "bastard")
    Word.create!(kind: :replaceable, word: "damn")
    record = described_class.record(
      game: game, country: country, sequence: 1, issued_at: issued_at,
      command: "tele Sylvania damn bastard", output: output, intercepted: true
    )

    expect(SeriousMatch.all.map { |match| [ match.recordable, match.word, match.game ] }).to eq([ [ record, "bastard", game ] ])
  end

  it "marks a command the gateway intercepted rather than forwarded" do
    record = described_class.record(
      game: game, country: country, sequence: 1,
      issued_at: issued_at, command: "country", output: [],
      intercepted: true
    )

    expect(record.intercepted?).to be(true)
  end

  it "is a no-op returning the existing row for a duplicate (game, country, sequence)" do
    described_class.record(
      game: game, country: country, sequence: 1,
      issued_at: issued_at, command: "move 5 5", output: output
    )

    again = described_class.record(
      game: game, country: country, sequence: 1,
      issued_at: issued_at, command: "move 5 5", output: output
    )

    expect(Command.where(game: game, country: country, sequence: 1).count).to eq(1)
    expect(again).to eq(Command.find_by(game: game, country: country, sequence: 1))
  end

  it "returns the row another post of the same command wrote first" do
    attributes = { game: game, country: country, sequence: 1, issued_at: issued_at, command: "map #", output: output }
    first = described_class.record(**attributes)
    looks = 0
    allow(Command).to receive(:find_by).and_wrap_original { |find, *args, **where| find.call(*args, **where) if (looks += 1) > 1 }

    expect(described_class.record(**attributes)).to eq(first)
    expect(Command.count).to eq(1)
  end

  it "returns nil when the game is unknown" do
    record = described_class.record(
      game: "nope", country: "Freedonia", sequence: 1,
      issued_at: issued_at, command: "move", output: output
    )

    expect(record).to be_nil
  end

  it "returns nil when the country is unknown in that game" do
    record = described_class.record(
      game: game, country: "Nobody", sequence: 1,
      issued_at: issued_at, command: "move", output: output
    )

    expect(record).to be_nil
  end

  it "returns nil without a sequence or a command" do
    expect(described_class.record(game: game, country: country, sequence: nil,
                                  issued_at: issued_at, command: "move", output: output)).to be_nil
    expect(described_class.record(game: game, country: country, sequence: 1,
                                  issued_at: issued_at, command: "", output: output)).to be_nil
  end

  it "refuses output that isn't plain JSON data, rather than storing its inspect text" do
    lines = ActionController::Parameters.new(lines: output).permit(lines: [ [ :kind, { runs: [ [ :text, :highlight ] ] } ] ])[:lines]

    expect {
      described_class.record(game: game, country: country, sequence: 1,
                             issued_at: issued_at, command: "move", output: lines)
    }.to raise_error(ArgumentError, /plain JSON data/)
    expect(Command.count).to eq(0)
  end
end
