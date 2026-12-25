require "rails_helper"

# Resolving a game-reference tag into the data an embed renders:
# snapshot/journal data with no live game, and only once the game is finished.
RSpec.describe GameReferenceResolver, type: :service do
  # The finished game embeds come from: resolvable to everyone.
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "finished", finished_at: Time.current) }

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
  describe "a game that isn't finished" do
    it "resolves nothing, and stores and draws nothing" do
      %w[pending running stopped].each do |status|
        unfinished = FactoryBot.create(:game, name: status, status: status)
        country = FactoryBot.create(:country, game: unfinished, name: "Freedonia")
        Command.create!(game: unfinished, country: country, sequence: 1, issued_at: Time.current, turn: 1, command: "map #", output: "ok")
        WorldSnapshot.capture!(
          game: unfinished, turn: 1,
          tables: { "sect" => [ sect(0, 0) ], "nat" => [ nat_record(1, "Freedonia") ],
                    "ship" => [ { "uid" => 12, "owner" => 1, "xloc" => 0, "yloc" => 0 } ],
                    "plane" => [], "land" => [], "nuke" => [] }
        )
        refs = [ "sector:0,0", "sector:0,0|turn:1..1", "unit:ship:12", "command:Freedonia:1" ].map { |tag| ref(tag, game_name: status) }

        expect(refs.map { |r| described_class.resolve(r) }).to all(be_nil)
        expect(Slice.count).to eq(0)

        unfinished.update!(status: "finished", finished_at: Time.current)
        expect(refs.map { |r| described_class.resolve(r) }).to all(be_present)
        Slice.delete_all
      end
    end
  end

  # R-50
  describe "#cache_key" do
    def key(tag, **options) = described_class.new(ref(tag, **options)).cache_key

    before { [ 1, 2 ].each { |turn| capture_sect([ sect(0, 0) ], turn: turn) } }

    it "differs for everything that changes what is shown" do
      other = FactoryBot.create(:game, name: "beta", status: "finished", finished_at: Time.current)
      capture_sect([ sect(0, 0) ], target_game: other, turn: 2)
      tags = %w[sector:1,3 sector:1,3|turn:1 sector:3,1 sector:-1,3 sector:1,3|size:3 unit:ship:1 unit:ship:1|turn:1 unit:ship:2 unit:plane:1]
      keys = tags.map { |tag| key(tag) } << key("sector:1,3", game_name: "beta")

      expect(keys).to all(be_present)
      expect(keys.uniq.size).to eq(keys.size)
    end

    it "is the same however the last turn and the usual size are asked for" do
      expect(key("sector:1,3")).to eq(key("sector:1,3|size:#{WorldPicture::USUAL_SIZE}|turn:2"))
    end

    it "changes when another turn is captured" do
      expect { capture_sect([ sect(0, 0) ], turn: 3) }.to change { key("sector:1,3|turn:9") }
    end

    it "is nil for a command, an animation, and a game that isn't finished" do
      expect([ key("command:Freedonia:1"), key("sector:1,3|turn:1..2"), key("sector:1,3", game_name: "nosuch") ]).to all(be_nil)

      game.update!(status: "running", finished_at: nil)
      expect(key("sector:1,3")).to be_nil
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
      payload = described_class.resolve(ref("sector:1,1"))

      expect(payload[:kind]).to eq(:sector)
      expect(payload[:centre]).to eq([ 1, 1 ])
      expect(payload[:turn]).to eq(1)
      expect(payload[:picture].countries.map(&:name)).to eq(%w[Freedonia Sylvania])
      expect(payload[:picture].sectors.map { |sector| [ sector.x, sector.y, sector.owner ] })
        .to eq([ [ 1, 1, 1 ], [ 11, 1, 2 ] ])
    end

    it "reaches as many rows and twice as many steps across as the size asks for" do
      capture_sect([ sect(1, 1, owner: 1), sect(5, 1), sect(1, 3), sect(7, 1), sect(1, 4) ])
      sectors = described_class.resolve(ref("sector:1,1|size:2"))[:picture].sectors

      expect(sectors.map { |sector| [ sector.x, sector.y ] }).to eq([ [ 1, 1 ], [ 5, 1 ], [ 1, 3 ] ])
    end

    it "resolves to the last captured turn when none is given" do
      capture_sect([ sect(0, 0, owner: 1) ], turn: 1)
      capture_sect([ sect(0, 0, owner: 2) ], turn: 2)
      payload = described_class.resolve(ref("sector:0,0"))

      expect(payload[:turn]).to eq(2)
    end

    it "returns nil when the centre is off the captured world" do
      capture_sect([ sect(5, 5) ])
      expect(described_class.resolve(ref("sector:50,50"))).to be_nil
    end

    it "returns nil when there is no snapshot for the game" do
      expect(described_class.resolve(ref("sector:1,1"))).to be_nil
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
      payload = described_class.resolve(ref("unit:ship:12"))

      expect(payload[:kind]).to eq(:unit)
      expect(payload[:unit_type]).to eq("ship")
      expect(payload[:record]["uid"]).to eq(12)
      expect(payload[:owners][1]).to eq("Freedonia")
    end

    it "returns nil when the uid is not in the table" do
      capture_sect([ sect(0, 0) ])
      expect(described_class.resolve(ref("unit:ship:99"))).to be_nil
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
      payload = described_class.resolve(ref("command:Freedonia:3"))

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
      expect(described_class.resolve(ref("command:Freedonia:4"))).to be_nil
    end

    it "returns nil when the country is not in the game" do
      expect(described_class.resolve(ref("command:Nobody:1"))).to be_nil
    end
  end

  # R-51
  describe "sector over a range of turns" do
    it "finds or creates the cached Slice and enqueues its render job" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      capture_sect([ sect(1, 1, owner: 2) ], turn: 2)

      queued_before = ActiveJob::Base.queue_adapter.enqueued_jobs.count
      payload = described_class.resolve(ref("sector:1,1|turn:1..2"))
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
      described_class.resolve(ref("sector:1,1|turn:1..2"))
      expect(ActiveJob::Base.queue_adapter.enqueued_jobs.drop(queued_before)).to be_empty
    end

    it "stops at the last captured turn, however far the reference asks" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      capture_sect([ sect(1, 1, owner: 2) ], turn: 2)

      expect(described_class.resolve(ref("sector:1,1|turn:1..999999"))[:slice].turn_to).to eq(2)
    end

    it "covers at most Slice::MAX_TURNS turns, from the first one asked for" do
      stub_const("Slice::MAX_TURNS", 2)
      (1..4).each { |turn| capture_sect([ sect(1, 1, owner: turn) ], turn: turn) }

      slices = [ "2..4", "2..3", "2..2" ].map { |turns| described_class.resolve(ref("sector:1,1|turn:#{turns}"))[:slice] }
      expect(slices.map { |slice| [ slice.turn_from, slice.turn_to ] }).to eq([ [ 2, 3 ], [ 2, 3 ], [ 2, 2 ] ])
    end

    it "doesn't rebuild the world for an animation it has seen before" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      first = described_class.resolve(ref("sector:1,1|turn:1..1"))
      expect(WorldSnapshot).not_to receive(:reconstruct)

      expect(described_class.resolve(ref("sector:1,1|turn:1..1"))).to eq(first)
    end

    it "keeps one animation for each size" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)

      slices = [ "", "|size:5", "|size:3" ].map { |size| described_class.resolve(ref("sector:1,1#{size}|turn:1..1"))[:slice] }
      expect(slices.map(&:size)).to eq([ 5, 5, 3 ])
      expect(slices.uniq.size).to eq(2)
    end

    it "gives a game with Slice::MOST_PER_GAME animations no new ones, and still shows the ones it has" do
      stub_const("Slice::MOST_PER_GAME", 2)
      other = FactoryBot.create(:game, name: "beta", status: "finished", finished_at: Time.current)
      [ game, other ].each { |target| capture_sect([ sect(1, 1, owner: 1), sect(3, 1) ], target_game: target) }
      asked = [ "sector:1,1", "sector:3,1", "sector:1,1|size:3", "sector:1,1" ]

      resolved = asked.map { |tag| described_class.resolve(ref("#{tag}|turn:1..1")) }
      expect(resolved.map(&:present?)).to eq([ true, true, false, true ])
      expect(game.slices.count).to eq(2)
      expect(described_class.resolve(ref("sector:1,1|size:3|turn:1..1", game_name: "beta"))).to be_present
    end

    it "returns nil for a range that ends before it begins, or begins after the last turn" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)
      expect(described_class.resolve(ref("sector:1,1|turn:2..1"))).to be_nil
      expect(described_class.resolve(ref("sector:1,1|turn:999998..999999"))).to be_nil
    end

    it "returns nil for a sector the world doesn't have, and stores nothing" do
      capture_sect([ sect(1, 1, owner: 1) ], turn: 1)

      [ "2,1", "9999,1", "1,-9999" ].each do |place|
        expect(described_class.resolve(ref("sector:#{place}|turn:1..1"))).to be_nil
        expect(described_class.resolve(ref("sector:#{place}|turn:1"))).to be_nil
      end
      expect(Slice.count).to eq(0)
    end

    it "returns nil when the first turn has no snapshot" do
      expect(described_class.resolve(ref("sector:1,1|turn:1..2"))).to be_nil
    end
  end
end
