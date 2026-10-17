require "rails_helper"

# R-41
RSpec.describe WorldReader, type: :service do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let(:country) { FactoryBot.create(:country, game: game, name: "Freedonia") }
  let(:t0) { Time.utc(2026, 9, 23, 10, 0, 0) }

  def sect_record(x, y, owner: 0)
    { "xloc" => x, "yloc" => y, "owner" => owner }
  end

  # Captures a snapshot for `turn`, then pins its captured_at to `time` so the
  # reader can be tested against a controlled clock.
  def capture_at(turn, time, sect)
    snapshot = WorldSnapshot.capture!(
      game: game, turn: turn,
      tables: { "sect" => sect, "nat" => [], "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )
    snapshot.update_column(:captured_at, time)
    snapshot
  end

  def command(sequence, time, text, turn: nil)
    Command.create!(
      game: game, country: country, sequence: sequence,
      issued_at: time, turn: turn, command: text,
      output: Command.gzip(JSON.generate([ { kind: "data", runs: [ { text: text, highlight: false } ] } ]))
    )
  end

  it "returns nil when the game has no snapshot at or before the time" do
    snapshot = capture_at(1, t0 + 1.minute, [ sect_record(0, 0, owner: 9) ])

    expect(described_class.state_at(game: game, at: t0)).to be_nil
    expect(described_class.state_at(game: game, at: snapshot.captured_at - 1.second)).to be_nil
  end

  it "returns the exact captured state at the governing turn, matching the snapshot taken then" do
    capture_at(1, t0, [ sect_record(0, 0, owner: 5) ])
    capture_at(2, t0 + 1.minute, [ sect_record(0, 0, owner: 7), sect_record(1, 1, owner: 2) ])

    result = described_class.state_at(game: game, at: t0 + 2.minutes)

    # The last capture before the target is turn 2; reconstruct returns the
    # same sect the capture stored.
    expect(result[:turn]).to eq(2)
    expect(result[:state]["sect"].find { |r| r["xloc"] == 0 }["owner"]).to eq(7)
    expect(result[:state]["sect"].map { |r| r["xloc"] }.sort).to eq([ 0, 1 ])
  end

  it "restores a state at or before a target that predates the next capture" do
    capture_at(1, t0, [ sect_record(0, 0, owner: 3) ])
    capture_at(2, t0 + 1.minute, [ sect_record(0, 0, owner: 4) ])

    before_next = described_class.state_at(game: game, at: t0 + 30.seconds)

    expect(before_next[:turn]).to eq(1)
    expect(before_next[:state]["sect"].first["owner"]).to eq(3)
  end

  it "returns only the commands issued after the governing snapshot, inclusive of the target" do
    capture_at(1, t0, [ sect_record(0, 0) ])
    command(1, t0 - 1.minute, "before", turn: 1)
    command(2, t0 + 10.seconds, "during", turn: 1)
    command(3, t0 + 30.seconds, "later", turn: 1)
    command(4, t0 + 30.seconds, "at_boundary", turn: 1)

    result = described_class.state_at(game: game, at: t0 + 30.seconds)

    # `before` ran before the snapshot captured, so its effect is already in
    # the state; the rest issued within (captured_at, target], so they are the
    # commands that happened after this state was true.
    expect(result[:commands].map { |c| c[:command] }).to eq([ "during", "later", "at_boundary" ])
  end

  it "orders multiple commands oldest first" do
    capture_at(1, t0, [ sect_record(0, 0) ])
    command(1, t0 + 5.seconds, "second")
    command(2, t0 + 2.seconds, "first")

    result = described_class.state_at(game: game, at: t0 + 1.minute)

    expect(result[:commands].map { |c| c[:command] }).to eq([ "first", "second" ])
  end

  it "includes the command's text, country, turn and decoded output" do
    capture_at(1, t0, [ sect_record(0, 0) ])
    command(1, t0 + 1.second, "census", turn: 2)

    entry = described_class.state_at(game: game, at: t0 + 1.minute)[:commands].first

    expect(entry[:country]).to eq("Freedonia")
    expect(entry[:turn]).to eq(2)
    expect(entry[:kind]).to eq("command")
    expect(entry[:output].first["runs"].first["text"]).to eq("census")
  end
end
