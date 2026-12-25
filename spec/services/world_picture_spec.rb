require "rails_helper"

# R-176
RSpec.describe WorldPicture, type: :service do
  def sect(x, y, **fields)
    { "xloc" => x, "yloc" => y, "des" => 0, "owner" => 0, "effic" => 0, "elev" => 0 }.merge(fields.stringify_keys)
  end

  def nation(number, name, **fields)
    { "cnum" => number, "cname" => name, "stat" => "active" }.merge(fields.stringify_keys)
  end

  it "shows every sector, claimed or not, in rows from the top" do
    picture = described_class.new({ "sect" => [ sect(1, 1, des: 5, owner: 2, effic: 60), sect(2, 0, des: 4), sect(0, 0) ] })

    expect(picture.sectors.map { |sector| [ sector.x, sector.y, sector.glyph, sector.owner, sector.efficiency ] })
      .to eq([ [ 0, 0, ".", 0, 0 ], [ 2, 0, "-", 0, 0 ], [ 1, 1, "c", 2, 60 ] ])
  end

  describe "how bright a sector is" do
    def level(**fields) = described_class.new({ "sect" => [ sect(0, 0, **fields) ] }).sectors.first.level

    it "is, in a country, half its efficiency and half what is in it" do
      full = { milit: 500, civil: 1000, gun: 100, shell: 200 }

      expect(level(des: 4, owner: 1)).to eq(0)
      expect(level(des: 4, owner: 1, effic: 100)).to eq(50)
      expect(level(des: 4, owner: 1, **full)).to eq(50)
      expect(level(des: 4, owner: 1, effic: 100, **full)).to eq(100)
    end

    it "counts soldiers for more than as many civilians" do
      expect(level(des: 4, owner: 1, milit: 300)).to be > level(des: 4, owner: 1, civil: 300)
    end

    it "doesn't let a huge stockpile of one thing outshine a sector with several" do
      expect(level(des: 4, owner: 1, iron: 9999)).to be < level(des: 4, owner: 1, civil: 400, milit: 60, food: 200)
    end

    it "is, on land nobody owns, how rich the ground is, whatever is left lying on it" do
      expect(level(des: 4, elev: 90, civil: 1000)).to eq(0)
      expect(level(des: 4, min: 90, gold: 60)).to eq(50)
      expect(level(des: 4, min: 100, gold: 100, uran: 100)).to eq(100)
    end

    it "is, at sea, how shallow the water is" do
      expect([ -127, -64, -1 ].map { |depth| level(elev: depth, fert: 100) }).to eq([ 0, 50, 100 ])
    end
  end

  it "puts a sector half a hex along from its neighbors in the next row" do
    first, second, below = described_class.new({ "sect" => [ sect(0, 0), sect(2, 0), sect(1, 1) ] }).sectors

    expect(below.left - first.left).to be_within(0.1).of((second.left - first.left) / 2)
    expect(below.top - first.top).to eq(described_class::STEP_Y)
  end

  it "marks each kind of unit in a sector once, and leaves out ones nobody owns" do
    ship = { "xloc" => 0, "yloc" => 0, "owner" => 1 }
    picture = described_class.new({ "sect" => [ sect(0, 0) ], "ship" => [ ship, ship ],
                                    "plane" => [ ship ], "land" => [ ship.merge("owner" => 0) ] })

    expect(picture.units.map { |unit| [ unit.kind, unit.owner ] }).to eq([ [ "ship", 1 ], [ "plane", 1 ] ])
  end

  it "counts each country's land, without the deity or unused countries, and finds the capitals still held" do
    picture = described_class.new({
      "sect" => [ sect(0, 0, owner: 1), sect(2, 0, owner: 1), sect(4, 0, owner: 1) ],
      "nat" => [ nation(0, "POGO", stat: "deity"), nation(2, "Sylvania", xcap: 4, ycap: 0),
                 nation(1, "Freedonia", xcap: 2, ycap: 0), nation(3, "", stat: "unused") ]
    })

    expect(picture.countries.map { |country| [ country.number, country.name, country.sectors ] })
      .to eq([ [ 1, "Freedonia", 3 ], [ 2, "Sylvania", 0 ] ])
    expect(picture.capitals.map(&:owner)).to eq([ 1 ])
  end

  it "wraps a window at the world's edges, keeping each sector's own name" do
    world = (-4..3).flat_map { |y| (-32..31).filter_map { |x| sect(x, y) if (x + y).even? } }
    sectors = described_class.new({ "sect" => world }, around: [ 31, 3 ], world: [ 64, 8 ]).sectors

    beyond = sectors.find { |sector| [ sector.x, sector.y ] == [ -32, -4 ] }
    center = sectors.find { |sector| [ sector.x, sector.y ] == [ 31, 3 ] }
    expect(beyond.left).to be > center.left
    expect(beyond.top).to be > center.top
  end

  it "keeps a country's name off the sector a window is around" do
    world = (-6..6).flat_map { |y| (-12..12).filter_map { |x| sect(x, y, des: 5, owner: 1) if (x + y).even? } }
    state = { "sect" => world, "nat" => [ nation(1, "Ruritania", xcap: 0, ycap: 0) ] }
    name = described_class.new(state, around: [ 0, 0 ], size: 2, world: [ 64, 32 ]).names.sole

    expect(name.top).not_to eq(0)
  end
end
