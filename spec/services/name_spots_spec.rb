require "rails_helper"

# R-176
RSpec.describe NameSpots, type: :service do
  # A map drawn in text, "#" for land and "C" for a capital, whose sectors sit
  # where x + y is even. Everything else is sea.
  def sectors(map, **state)
    map.lines(chomp: true).each_with_index.flat_map do |line, y|
      line.chars.each_with_index.filter_map do |char, x|
        { "xloc" => x, "yloc" => y, "des" => char == "." ? 0 : 4, "owner" => 0 } if (x + y).even?
      end
    end.then { |sect| WorldPicture.new({ "sect" => sect }.merge(state)).sectors }
  end

  def place(spot) = [ (spot.first / WorldPicture::STEP_X).round, (spot.last / WorldPicture::STEP_Y).round ]

  def spot(sectors, name, x, y)
    capital = sectors.find { |sector| [ sector.x, sector.y ] == [ x, y ] }
    place(described_class.new(sectors).spot(name, capital.left, capital.top))
  end

  # The places the name touches, on its own row.
  def touched(name, (column, row))
    reach = name.length * described_class::LETTER_WIDTH / 2 / WorldPicture::STEP_X + 1
    ((column - reach).ceil..(column + reach).floor).map { |x| [ x, row ] }
  end

  let(:island) do
    sectors(<<~MAP)
      ........................
      ........................
      .......#######..........
      ......#########.........
      .......#######..........
      ........................
      ........................
    MAP
  end

  it "puts a name in the sea, right beside the land its capital is on" do
    column, row = spot(island, "Freedonia", 10, 2)

    land = island.reject(&:sea).map { |sector| [ sector.x, sector.y ] }
    expect(touched("Freedonia", [ column, row ]) & land).to be_empty
    expect([ column, row ]).to eq([ 11, 1 ]).or eq([ 9, 1 ])
  end

  it "keeps a name on the map" do
    corner = sectors("##......\n##......\n........")

    column, = spot(corner, "Ruritania", 0, 0)
    expect(touched("Ruritania", [ column, 0 ]).map(&:first).minmax).to satisfy { |first, last| first >= -1 && last <= 8 }
  end

  it "keeps two neighbors' names apart, each nearer its own land" do
    strait = sectors(<<~MAP)
      ..............................
      ..#######..........#######....
      ..#######..........#######....
      ..#######..........#######....
      ..............................
    MAP
    left, right = spot(strait, "Ruritania", 7, 1), spot(strait, "Graustark", 19, 3)

    expect(touched("Ruritania", left) & touched("Graustark", right)).to be_empty
    expect(left.first).to be < 14
    expect(right.first).to be > 14
  end

  it "covers as little land as it can where no sea is wide enough" do
    crowded = sectors("##########\n##....####\n##########")

    column, row = spot(crowded, "Lilliput", 0, 0)
    expect(row).to eq(1)
    expect(column).to be_between(3, 5)
  end

  it "keeps off a place that has to stay clear, even where that is the best spot" do
    usual = spot(island, "Freedonia", 10, 2)
    capital = island.find { |sector| [ sector.x, sector.y ] == [ 10, 2 ] }
    moved = place(described_class.new(island, clear: usual).spot("Freedonia", capital.left, capital.top))

    expect(touched("Freedonia", moved)).not_to include(usual)
  end

  it "covers a place that has to stay clear when the map has no room beside it" do
    row = sectors("#...")

    expect(place(described_class.new(row, clear: [ 2, 0 ]).spot("Ruritania", 0, 0)).last).to eq(0)
  end

  it "counts a bridge as the sea it stands on, so building one moves nothing" do
    sect = island.map { |sector| { "xloc" => sector.x, "yloc" => sector.y, "des" => sector.sea ? 0 : 4, "elev" => sector.sea ? -20 : 20 } }
    before = WorldPicture.new({ "sect" => sect }).sectors
    after = WorldPicture.new({ "sect" => sect.map { |record| record["yloc"] == 1 ? record.merge("des" => 26, "owner" => 1) : record } }).sectors

    expect(spot(after, "Freedonia", 10, 2)).to eq(spot(before, "Freedonia", 10, 2))
  end
end
