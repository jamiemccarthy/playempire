require "rails_helper"

# Resolving a game-reference tag into the data an embed renders:
# snapshot/journal data with no live game, gated by the same visibility rule as
# snapshots and the timeline (finished games public, running games admin-only).
RSpec.describe GameReferenceResolver, type: :service do
  # The finished game embeds come from: resolvable to everyone.
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "finished", finished_at: Time.current) }
  # The running game embeds must hide from players.
  let(:running) { FactoryBot.create(:game, name: "live", status: "running") }
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:player) { FactoryBot.create(:user) }

  def sect(x, y, owner: 0)
    { "xloc" => x, "yloc" => y, "owner" => owner, "effic" => 100 }
  end

  def nat_record(cnum, cname)
    { "cnum" => cnum, "cname" => cname }
  end

  def capture_sect(grid, target_game: game, turn: 1)
    WorldSnapshot.capture!(
      game: target_game, turn: turn,
      tables: { "sect" => grid, "nat" => [ nat_record(1, "Freedonia"), nat_record(2, "Sylvania") ],
                "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )
  end

  def ref(tag, game_name: "alpha")
    GameReference.extract("[[game:#{game_name}|#{tag}]]").first
  end

  # R-50
  describe "visibility (shared with GameHistoryAccess)" do
    it "keeps a running game's reference as text for a player in it" do
      capture_sect([ sect(0, 0) ], target_game: running)
      r = ref("sector:0,0", game_name: "live")
      expect(described_class.resolve(r, viewer: player)).to be_nil
    end

    it "resolves a finished game for a non-admin" do
      capture_sect([ sect(0, 0) ])
      expect(described_class.resolve(ref("sector:0,0"), viewer: player)).to be_present
    end

    it "resolves a running game for an admin" do
      capture_sect([ sect(0, 0) ], target_game: running)
      r = ref("sector:0,0", game_name: "live")
      expect(described_class.resolve(r, viewer: admin)).to be_present
    end
  end

  # R-50
  describe "sector window" do
    it "returns the centre and a picture of the sectors around it" do
      capture_sect([
        sect(1, 1, owner: 1),
        sect(11, 1, owner: 2),
        sect(13, 1, owner: 2),
        sect(1, 7, owner: 2)
      ])
      payload = described_class.resolve(ref("sector:1,1"), viewer: nil)

      expect(payload[:kind]).to eq(:sector)
      expect(payload[:centre]).to eq([ 1, 1 ])
      expect(payload[:turn]).to eq(1)
      expect(payload[:picture].countries.map(&:name)).to eq(%w[Freedonia Sylvania])
      expect(payload[:picture].sectors.map { |sector| [ sector.x, sector.y, sector.owner ] })
        .to eq([ [ 1, 1, 1 ], [ 11, 1, 2 ] ])
    end

    it "resolves to the last captured turn when none is given" do
      capture_sect([ sect(0, 0, owner: 1) ], turn: 1)
      capture_sect([ sect(0, 0, owner: 2) ], turn: 2)
      payload = described_class.resolve(ref("sector:0,0"), viewer: nil)

      expect(payload[:turn]).to eq(2)
    end

    it "returns nil when the centre is off the captured world" do
      capture_sect([ sect(5, 5) ])
      expect(described_class.resolve(ref("sector:50,50"), viewer: nil)).to be_nil
    end

    it "returns nil when there is no snapshot for the game" do
      expect(described_class.resolve(ref("sector:1,1"), viewer: nil)).to be_nil
    end
  end

  # R-50
  describe "unit" do
    it "returns the unit's record and its owner's name at the turn" do
      WorldSnapshot.capture!(
        game: game, turn: 1,
        tables: { "sect" => [], "nat" => [ nat_record(1, "Freedonia") ],
                  "ship" => [ { "uid" => 12, "owner" => 1, "xloc" => 3, "yloc" => 4 } ],
                  "plane" => [], "land" => [], "nuke" => [] }
      )
      payload = described_class.resolve(ref("unit:ship:12"), viewer: nil)

      expect(payload[:kind]).to eq(:unit)
      expect(payload[:unit_type]).to eq("ship")
      expect(payload[:record]["uid"]).to eq(12)
      expect(payload[:owners][1]).to eq("Freedonia")
    end

    it "returns nil when the uid is not in the table" do
      capture_sect([ sect(0, 0) ])
      expect(described_class.resolve(ref("unit:ship:99"), viewer: nil)).to be_nil
    end
  end

  # R-50
  describe "command" do
    let(:country) { FactoryBot.create(:country, game: game, name: "Freedonia") }

    it "returns the journaled command for a country and sequence" do
      Command.create!(
        game: game, country: country, sequence: 3, issued_at: Time.current, turn: 2,
        command: "probe 2,2",
        output: Command.gzip(JSON.generate([ [ { "text" => "probe 2,2" } ] ]))
      )
      payload = described_class.resolve(ref("command:Freedonia:3"), viewer: nil)

      expect(payload[:kind]).to eq(:command)
      expect(payload[:command].command).to eq("probe 2,2")
      expect(payload[:command].country).to eq(country)
    end

    it "returns nil when the country has no command at that sequence" do
      Command.create!(
        game: game, country: country, sequence: 3, issued_at: Time.current, turn: 2,
        command: "probe 2,2",
        output: Command.gzip(JSON.generate([]))
      )
      expect(described_class.resolve(ref("command:Freedonia:4"), viewer: nil)).to be_nil
    end

    it "returns nil when the country is not in the game" do
      expect(described_class.resolve(ref("command:Nobody:1"), viewer: nil)).to be_nil
    end
  end

  # R-51
  describe "sector over a range of turns" do
    it "finds or creates the cached Slice and enqueues its render job" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      capture_sect([ sect(1, 1, owner: 2) ], turn: 2)

      queued_before = ActiveJob::Base.queue_adapter.enqueued_jobs.count
      payload = described_class.resolve(ref("sector:1,1@1..2"), viewer: nil)
      enqueued = ActiveJob::Base.queue_adapter.enqueued_jobs.drop(queued_before)

      expect(Slice.count).to eq(1)
      expect(enqueued.map { |job| job[:job] }).to include(SliceRenderJob)
      expect(payload[:kind]).to eq(:animation)
      expect(payload[:slice].turn_from).to eq(1)
      expect(payload[:slice].turn_to).to eq(2)
    end

    it "does not enqueue again once it is drawn" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      capture_sect([ sect(1, 1, owner: 2) ], turn: 2)
      slice = Slice.create!(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 2)
      slice.attach_gif("fake")

      queued_before = ActiveJob::Base.queue_adapter.enqueued_jobs.count
      described_class.resolve(ref("sector:1,1@1..2"), viewer: nil)
      expect(ActiveJob::Base.queue_adapter.enqueued_jobs.drop(queued_before)).to be_empty
    end

    it "stops at the last captured turn, however far the reference asks" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      capture_sect([ sect(1, 1, owner: 2) ], turn: 2)

      expect(described_class.resolve(ref("sector:1,1@1..999999"), viewer: nil)[:slice].turn_to).to eq(2)
    end

    it "covers at most Slice::MAX_TURNS turns, from the first one asked for" do
      stub_const("Slice::MAX_TURNS", 2)
      (1..4).each { |turn| capture_sect([ sect(1, 1, owner: turn) ], turn: turn) }

      slices = [ "2..4", "2..3", "2..2" ].map { |turns| described_class.resolve(ref("sector:1,1@#{turns}"), viewer: nil)[:slice] }
      expect(slices.map { |slice| [ slice.turn_from, slice.turn_to ] }).to eq([ [ 2, 3 ], [ 2, 3 ], [ 2, 2 ] ])
    end

    it "doesn't rebuild the world for an animation it has seen before" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      first = described_class.resolve(ref("sector:1,1@1..1"), viewer: nil)
      expect(WorldSnapshot).not_to receive(:reconstruct)

      expect(described_class.resolve(ref("sector:1,1@1..1"), viewer: nil)).to eq(first)
    end

    it "returns nil for a range that ends before it begins, or begins after the last turn" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      expect(described_class.resolve(ref("sector:1,1@2..1"), viewer: nil)).to be_nil
      expect(described_class.resolve(ref("sector:1,1@999998..999999"), viewer: nil)).to be_nil
    end

    it "returns nil for a sector the world doesn't have, and stores nothing" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)

      [ "2,1", "9999,1", "1,-9999" ].each do |place|
        expect(described_class.resolve(ref("sector:#{place}@1..1"), viewer: nil)).to be_nil
        expect(described_class.resolve(ref("sector:#{place}@1"), viewer: nil)).to be_nil
      end
      expect(Slice.count).to eq(0)
    end

    it "returns nil when the first turn has no snapshot" do
      expect(described_class.resolve(ref("sector:1,1@1..2"), viewer: nil)).to be_nil
    end
  end
end
