require "rails_helper"

# R-177
RSpec.describe WorldMovie, type: :service do
  let(:game) { FactoryBot.create(:game, status: "finished", finished_at: Time.current) }

  def sect(x, owner: 0, **fields)
    { "xloc" => x, "yloc" => 0, "des" => 4, "owner" => owner, "effic" => 0 }.merge(fields.stringify_keys)
  end

  def nation(number, name, capital:, stat: "active")
    { "cnum" => number, "cname" => name, "stat" => stat, "xcap" => capital, "ycap" => 0 }
  end

  def capture(turn, sectors, nations: [ nation(1, "Freedonia", capital: 0), nation(2, "Sylvania", capital: 8) ], ships: [])
    WorldSnapshot.capture!(game: game, turn: turn, tables: {
      "sect" => sectors, "nat" => nations, "ship" => ships, "plane" => [], "land" => [], "nuke" => []
    })
  end

  def movie = JSON.parse(described_class.json(game))
  def news = movie["frames"].map { |frame| frame["news"] }

  it "has a frame for every captured turn, the first whole and the rest only what changed" do
    capture(1, [ sect(0, owner: 1), sect(2), sect(8, owner: 2) ])
    capture(2, [ sect(0, owner: 1), sect(2, owner: 1, des: 5, effic: 12), sect(8, owner: 2) ])
    capture(4, [ sect(0, owner: 1), sect(2, owner: 1, des: 5, effic: 12), sect(8, owner: 2) ])

    expect(movie["frames"].map { |frame| [ frame["turn"], frame["sectors"] ] }).to eq([
      [ 1, [ [ 0, 0, "-", 1, 0, 0 ], [ 2, 0, "-", 0, 0, 0 ], [ 8, 0, "-", 2, 0, 0 ] ] ],
      [ 2, [ [ 2, 0, "c", 1, 12, 5 ] ] ],
      [ 4, [] ]
    ])
    expect(movie["frames"].map { |frame| frame.key?("units") }).to eq([ true, false, false ])
  end

  it "ends on the same world the last snapshot holds, across full snapshots and deltas" do
    (1..(WorldSnapshot::FULL_INTERVAL + 2)).each { |turn| capture(turn, [ sect(0, owner: 1, effic: turn), sect(2, owner: turn % 3) ]) }

    drawn = movie["frames"].flat_map { |frame| frame["sectors"] }.to_h { |sector| [ sector.first(2), sector.drop(2) ] }
    last = WorldPicture.new(WorldSnapshot.reconstruct(game: game, turn: WorldSnapshot.last_turn(game)))
    expect(drawn).to eq(last.sectors.to_h { |sector| [ [ sector.x, sector.y ], [ sector.glyph, sector.owner, sector.efficiency, sector.level ] ] })
  end

  it "has a sector again when only what is in it changed enough to see" do
    capture(1, [ sect(0, owner: 1, civil: 100), sect(2, owner: 1, civil: 100) ])
    capture(2, [ sect(0, owner: 1, civil: 1000), sect(2, owner: 1, civil: 101) ])

    expect(movie["frames"].last["sectors"]).to eq([ [ 0, 0, "-", 1, 0, 15 ] ])
  end

  it "tells of a sanctuary broken, land claimed and a first ship" do
    capture(1, [ sect(0, owner: 1), sect(2), sect(4) ], nations: [ nation(1, "Freedonia", capital: 0, stat: "sanctuary") ])
    ship = { "uid" => 1, "owner" => 1, "xloc" => 0, "yloc" => 0 }
    capture(2, [ sect(0, owner: 1), sect(2, owner: 1), sect(4, owner: 1) ],
            nations: [ nation(1, "Freedonia", capital: 0) ], ships: [ ship ])
    capture(3, [ sect(0, owner: 1), sect(2, owner: 1), sect(4, owner: 1) ],
            nations: [ nation(1, "Freedonia", capital: 0) ], ships: [ ship, ship.merge("uid" => 2) ])

    expect(news).to eq([ nil, [ [ 1, " breaks sanctuary" ], [ 1, " claims 2 sectors" ], [ 1, " launches its first ship" ] ], nil ])
  end

  it "tells first of a country beaten, then of its capital and its land" do
    capture(1, [ sect(0, owner: 1), sect(8, owner: 2) ])
    capture(2, [ sect(0, owner: 1), sect(8, owner: 1) ])

    expect(news.last).to eq([ [ 2, " loses its last sector" ], [ 1, " takes the capital of ", 2 ], [ 1, " takes 1 sector from ", 2 ] ])
  end

  it "calls each country by the name it ended with" do
    capture(1, [ sect(0, owner: 1) ], nations: [ nation(1, "Country1", capital: 0) ])
    capture(2, [ sect(0, owner: 1) ], nations: [ nation(1, "Freedonia", capital: 0) ])

    expect(movie["countries"]).to eq("1" => { "name" => "Freedonia", "color" => 1 })
  end

  it "gives each name's place once, and again only when a capital moves or falls" do
    land = [ sect(0, owner: 1), sect(2), sect(8, owner: 2) ] + (10..40).step(2).map { |x| sect(x, des: 0) }
    capture(1, land)
    capture(2, land.map { |sector| sector.merge("effic" => 50, "milit" => 200) },
            ships: [ { "uid" => 1, "owner" => 1, "xloc" => 20, "yloc" => 0 } ])
    capture(3, land.map { |sector| sector["xloc"] == 8 ? sector.merge("owner" => 1) : sector })

    first, second, third = movie["frames"].map { |frame| frame["names"] }
    expect(first.map(&:last)).to eq([ 1, 2 ])
    expect(second).to be_nil
    expect(third).to eq(first.first(1))
  end
end
