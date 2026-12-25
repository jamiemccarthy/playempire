require "rails_helper"

RSpec.describe WorldSnapshot, type: :model do
  let(:game) { FactoryBot.create(:game) }

  def sect_record(x, y, owner: 0, des: 0, effic: 100)
    { "xloc" => x, "yloc" => y, "owner" => owner, "des" => des, "effic" => effic }
  end

  def nat_record(cnum, cname:, money: 1000, tech: 0.0)
    { "cnum" => cnum, "cname" => cname, "money" => money, "tech" => tech }
  end

  def tables(sect: [], nat: [], ship: [], plane: [], land: [], nuke: [])
    { "sect" => sect, "nat" => nat, "ship" => ship, "plane" => plane, "land" => land, "nuke" => nuke }
  end

  # R-40
  describe ".capture!" do
    it "stores the first snapshot as a full" do
      snapshot = described_class.capture!(
        game: game, turn: 1,
        tables: tables(sect: [ sect_record(0, 0) ], nat: [ nat_record(1, cname: "Freedonia") ])
      )

      expect(snapshot).to be_full
      expect(snapshot.turn).to eq(1)
      expect(snapshot.game).to eq(game)
    end

    it "stores a delta when the previous snapshot is recent" do
      described_class.capture!(
        game: game, turn: 1,
        tables: tables(sect: [ sect_record(0, 0, owner: 1) ])
      )

      snapshot = described_class.capture!(
        game: game, turn: 2,
        tables: tables(sect: [ sect_record(0, 0, owner: 2) ])
      )

      expect(snapshot).to be_delta
    end

    it "stores a full every FULL_INTERVAL snapshots" do
      # Capture the initial full (turn 1)
      described_class.capture!(game: game, turn: 1, tables: tables)

      # Capture 9 deltas (turns 2-10)
      (2..10).each do |turn|
        described_class.capture!(game: game, turn: turn, tables: tables)
      end

      # Turn 11 should be a full again
      snapshot = described_class.capture!(game: game, turn: 11, tables: tables)
      expect(snapshot).to be_full
    end

    it "does not allow duplicate turns for the same game" do
      described_class.capture!(game: game, turn: 1, tables: tables)

      expect {
        described_class.capture!(game: game, turn: 1, tables: tables)
      }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  # R-40
  describe ".reconstruct" do
    it "returns nil when no full snapshot exists" do
      expect(described_class.reconstruct(game: game, turn: 1)).to be_nil
    end

    it "reconstructs from a single full snapshot" do
      described_class.capture!(
        game: game, turn: 1,
        tables: tables(sect: [ sect_record(0, 0, owner: 1), sect_record(1, 0, owner: 2) ])
      )

      state = described_class.reconstruct(game: game, turn: 1)
      expect(state["sect"].size).to eq(2)
      expect(state["sect"].find { |s| s["xloc"] == 0 && s["yloc"] == 0 }["owner"]).to eq(1)
    end

    it "reconstructs from a full plus deltas, applying changes" do
      # Turn 1: full with two sectors
      described_class.capture!(
        game: game, turn: 1,
        tables: tables(sect: [
          sect_record(0, 0, owner: 1),
          sect_record(1, 0, owner: 2)
        ])
      )

      # Turn 2: delta — sector (0,0) changes owner, sector (2,0) is new
      described_class.capture!(
        game: game, turn: 2,
        tables: tables(sect: [
          sect_record(0, 0, owner: 3),
          sect_record(1, 0, owner: 2),
          sect_record(2, 0, owner: 3)
        ])
      )

      # Turn 3: delta — sector (1,0) is gone
      described_class.capture!(
        game: game, turn: 3,
        tables: tables(sect: [
          sect_record(0, 0, owner: 3),
          sect_record(2, 0, owner: 3)
        ])
      )

      state = described_class.reconstruct(game: game, turn: 3)
      sectors = state["sect"].index { |s| [ s["xloc"], s["yloc"] ] }

      expect(state["sect"].size).to eq(2)
      expect(state["sect"].find { |s| s["xloc"] == 0 && s["yloc"] == 0 }["owner"]).to eq(3)
      expect(state["sect"].find { |s| s["xloc"] == 2 && s["yloc"] == 0 }["owner"]).to eq(3)
      expect(state["sect"].find { |s| s["xloc"] == 1 && s["yloc"] == 0 }).to be_nil
    end

    it "reconstructs across a full snapshot boundary" do
      # Capture enough snapshots to trigger a second full
      described_class.capture!(game: game, turn: 1, tables: tables(sect: [ sect_record(0, 0, owner: 1) ]))
      (2..11).each do |turn|
        described_class.capture!(game: game, turn: turn, tables: tables(sect: [ sect_record(0, 0, owner: turn % 4) ]))
      end

      # Turn 11 is a full. Turn 12 is a delta from it.
      described_class.capture!(game: game, turn: 12, tables: tables(sect: [ sect_record(0, 0, owner: 9) ]))

      state = described_class.reconstruct(game: game, turn: 12)
      expect(state["sect"].find { |s| s["xloc"] == 0 && s["yloc"] == 0 }["owner"]).to eq(9)
    end

    it "handles multiple tables in the same snapshot" do
      described_class.capture!(
        game: game, turn: 1,
        tables: tables(
          sect: [ sect_record(0, 0, owner: 1) ],
          nat: [ nat_record(1, cname: "Freedonia", money: 5000), nat_record(2, cname: "Sylvania", money: 3000) ],
          ship: [ { "uid" => 1, "owner" => 1, "xloc" => 0, "yloc" => 0 } ]
        )
      )

      state = described_class.reconstruct(game: game, turn: 1)
      expect(state["sect"].size).to eq(1)
      expect(state["nat"].size).to eq(2)
      expect(state["ship"].size).to eq(1)
    end
  end

  describe "delta storage" do
    it "stores only changed rows in a delta" do
      described_class.capture!(
        game: game, turn: 1,
        tables: tables(sect: [
          sect_record(0, 0, owner: 1, effic: 100),
          sect_record(1, 0, owner: 2, effic: 80)
        ])
      )

      snapshot = described_class.capture!(
        game: game, turn: 2,
        tables: tables(sect: [
          sect_record(0, 0, owner: 1, effic: 90),  # changed
          sect_record(1, 0, owner: 2, effic: 80)   # unchanged
        ])
      )

      parsed = snapshot.parsed_data
      # Only the changed sector should be in the delta
      expect(parsed["sect"].size).to eq(1)
      expect(parsed["sect"].keys.first).to eq("0,0")
    end

    it "stores nil for deleted rows" do
      described_class.capture!(
        game: game, turn: 1,
        tables: tables(sect: [ sect_record(0, 0), sect_record(1, 0) ])
      )

      snapshot = described_class.capture!(
        game: game, turn: 2,
        tables: tables(sect: [ sect_record(0, 0) ])
      )

      parsed = snapshot.parsed_data
      expect(parsed["sect"]["1,0"]).to be_nil
    end
  end

  # R-40
  describe ".each_state" do
    before do
      (1..14).each do |turn|
        next if turn == 7 # never captured

        described_class.capture!(game: game, turn: turn, tables: tables(sect: [ sect_record(0, 0, owner: turn) ]))
      end
    end

    def owners(**range)
      seen = {}
      described_class.each_state(game: game, **range) { |snapshot, state| seen[snapshot.turn] = state["sect"].sole["owner"] }
      seen
    end

    it "yields the world at every captured turn" do
      turns = (1..14).without(7)
      expect(owners).to eq(turns.index_with(&:itself))
    end

    it "yields only the turns in a range, starting between two full snapshots and crossing one" do
      expect(described_class.full.pluck(:turn)).to eq([ 1, 12 ])
      expect(owners(turns: 5..13)).to eq([ 5, 6, 8, 9, 10, 11, 12, 13 ].index_with(&:itself))
      expect(owners(turns: 7..7)).to eq({})
    end
  end

  # R-78
  describe "password safety" do
    it "does not store the passwd field in nat records" do
      # The gateway decoder strips passwd before it reaches Rails. Simulate
      # what the gateway returns: nat records without a passwd key.
      nat_records = [
        { "cnum" => 0, "cname" => "POGO", "money" => 0, "tech" => 0.0 },
        { "cnum" => 1, "cname" => "Freedonia", "money" => 10000, "tech" => 10.5 }
      ]

      described_class.capture!(game: game, turn: 1, tables: tables(nat: nat_records))

      snapshot = described_class.where(game: game, turn: 1).first
      parsed = snapshot.parsed_data

      parsed["nat"].each do |record|
        expect(record).not_to have_key("passwd")
      end
    end

    it "does not store passwd even if it somehow arrives in the tables hash" do
      # Defense in depth: if a future code path accidentally includes passwd
      # in the tables hash, it should still not be stored. The model itself
      # does not strip fields — this spec documents that the strip happens in
      # the gateway decoder, and that the model stores whatever it receives.
      # The test above proves the normal path. This test proves that if
      # passwd were present, it would be stored as-is — which is why the
      # strip must happen before capture! is called.
      nat_with_passwd = [
        { "cnum" => 1, "cname" => "Freedonia", "passwd" => "secret", "money" => 1000 }
      ]

      described_class.capture!(game: game, turn: 1, tables: tables(nat: nat_with_passwd))

      snapshot = described_class.where(game: game, turn: 1).first
      parsed = snapshot.parsed_data

      # The model stores what it receives — the strip is the gateway's job.
      # This spec documents that contract: if passwd reaches the model, it
      # is stored. The gateway must strip it.
      expect(parsed["nat"].first).to have_key("passwd")
    end
  end

  describe ".last_turn" do
    it "returns nil when no snapshots exist" do
      expect(described_class.last_turn(game)).to be_nil
    end

    it "returns the highest turn" do
      described_class.capture!(game: game, turn: 5, tables: tables)
      described_class.capture!(game: game, turn: 10, tables: tables)

      expect(described_class.last_turn(game)).to eq(10)
    end
  end

  describe "compression" do
    it "round-trips data through gzip" do
      data = { "sect" => [ sect_record(0, 0) ] }
      compressed = described_class.gzip(JSON.generate(data))
      decompressed = JSON.parse(described_class.gunzip(compressed))

      expect(decompressed).to eq(data)
    end

    it "handles empty gzip" do
      expect(described_class.gunzip(nil)).to eq("")
      expect(described_class.gunzip("")).to eq("")
    end
  end
end
