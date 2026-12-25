# What a map of the whole world shows at one captured turn: every sector's
# type, owner and efficiency, how bright to draw it, the units standing on
# them, and each country's capital. It is the deity's view, so it is only for history a viewer
# may see (GameHistoryAccess, D-36).
#
# Three things draw from it, so they agree: the SVG on a page
# (world_maps/_map), the movie of a game (WorldMovie) and the animated GIF in a
# forum post (SliceRenderer).
#
# `state` is a world as WorldSnapshot.reconstruct returns it. With `around:`
# and `world:`, only the sectors near [x, y] are shown, `size:` rows of them each
# way, and the window wraps at the edges of a world that is `world` ([width,
# height]).
class WorldPicture
  # A hex is drawn with its points up and down, RADIUS from its center to a
  # point. Empire numbers the sectors in a row by twos, so one step of x is
  # half a hex.
  RADIUS = 10
  STEP_X = RADIUS * Math.sqrt(3) / 2
  STEP_Y = RADIUS * 1.5

  # How many rows a window has above and below its center. It reaches twice as
  # many steps of x to each side, which makes it about as wide as it is tall.
  SIZES = 2..10
  USUAL_SIZE = 5

  # How many colors countries are told apart by. A game with more countries
  # uses them again, and the names on the map say which is which.
  COLORS = 8

  # Empire's heights run from -127 (deep sea) to 127 (a peak).
  HIGHEST = 127.0

  SEA = "."

  # What makes a country's sector bright besides its efficiency: how much each
  # thing in it adds, out of 100, once there is as much of it as the second
  # number. Less adds less, but a quarter of that much still adds half, so
  # ordinary amounts show and a huge stockpile of one thing can't outshine
  # everything else. A sector with several of them reaches 100. Soldiers count
  # for more than civilians.
  HOLDINGS = {
    "milit" => [ 45, 500 ], "civil" => [ 30, 1000 ], "uw" => [ 10, 500 ], "food" => [ 10, 1000 ],
    "gun" => [ 20, 100 ], "shell" => [ 15, 200 ], "petrol" => [ 10, 500 ], "iron" => [ 10, 1000 ],
    "dust" => [ 10, 500 ], "bar" => [ 15, 200 ], "oil" => [ 10, 500 ], "lcm" => [ 10, 500 ],
    "hcm" => [ 15, 500 ], "rad" => [ 10, 200 ]
  }.freeze

  # What is in the ground, each from 0 to 100. Land is rich in at most three of
  # them at once, so this many hundreds is as rich as it gets.
  GROUND = %w[min gold fert ocontent uran].freeze
  RICHEST = 3

  # Levels go up in steps of this, so that a few people more or less isn't a
  # change for a replay to draw.
  LEVEL_STEP = 5

  # Where a unit's marker goes in its hex, from the center, so that ships,
  # planes and land units in one sector don't cover each other or its letter.
  UNIT_OFFSETS = { "ship" => [ -4, 5 ], "plane" => [ 4.5, -4.5 ], "land" => [ -4.5, -4.5 ] }.freeze
  AT_SEA = [ 0, 0 ].freeze

  # The shapes to draw, each around 0,0. A hex is just short of its full size,
  # so that neighbors show a line of sea between them.
  HEX = [ 30, 90, 150, 210, 270, 330 ].map do |degrees|
    [ Math.cos(degrees * Math::PI / 180), Math.sin(degrees * Math::PI / 180) ]
      .map { |side| (side * RADIUS * 0.96).round(2) }
  end.freeze

  # A ship seen from the side, a plane from above, and a flag for land units,
  # each as polygons.
  UNIT_SHAPES = {
    "ship" => [ [ [ -5, 0 ], [ 5, 0 ], [ 3.4, 2.8 ], [ -3.4, 2.8 ] ],
                [ [ -2.6, -1.9 ], [ -0.8, -1.9 ], [ -0.8, -4.4 ], [ 0.8, -4.4 ], [ 0.8, -1.9 ], [ 2.6, -1.9 ],
                  [ 2.6, 0 ], [ -2.6, 0 ] ] ],
    "plane" => [ [ [ 0, -4 ], [ 0.8, -1 ], [ 4.2, 1.4 ], [ 4.2, 2.4 ], [ 0.8, 1.2 ], [ 0.5, 3 ], [ 1.7, 4 ],
                   [ -1.7, 4 ], [ -0.5, 3 ], [ -0.8, 1.2 ], [ -4.2, 2.4 ], [ -4.2, 1.4 ], [ -0.8, -1 ] ] ],
    "land" => [ [ [ -3, -3.4 ], [ 3, -3.4 ], [ 3, 0.8 ], [ -1.8, 0.8 ], [ -1.8, 3.6 ], [ -3, 3.6 ] ] ]
  }.freeze

  # `level` is how bright to draw a sector, from 0 to 100: for a country's, how
  # built up and full it is; for land nobody owns, how rich the ground is; for
  # sea, how shallow. `sea` is whether water is under it, as it is under a
  # bridge. `left` and `top` are the center of its hex.
  Sector = Data.define(:x, :y, :left, :top, :glyph, :owner, :efficiency, :level, :sea)
  Unit = Data.define(:left, :top, :kind, :owner)
  Capital = Data.define(:left, :top, :owner)
  # `left` and `top` are the middle of the text.
  Name = Data.define(:left, :top, :text, :owner)
  Country = Data.define(:number, :name, :color, :sectors)

  def self.color(number) = (number - 1) % COLORS + 1

  def initialize(state, around: nil, size: USUAL_SIZE, world: nil)
    @state = state
    @around = around
    @size = size
    @world = world
  end

  # In rows from the top, each from the left.
  def sectors
    @sectors ||= places.map do |x, y, record|
      glyph = EmpireSectorTypes.glyph(record["des"].to_i)
      Sector.new(x: record["xloc"], y: record["yloc"], left: left(x), top: top(y), glyph: glyph,
                 owner: record["owner"].to_i, efficiency: record["effic"].to_i,
                 level: level(record, glyph),
                 sea: glyph == SEA || record["elev"].to_i.negative?)
    end
  end

  # One marker for each kind of unit in a sector, whatever number are there.
  def units
    @units ||= UNIT_OFFSETS.keys.flat_map do |kind|
      Array(@state[kind]).select { |unit| unit["owner"].to_i.positive? }
        .uniq { |unit| [ unit["xloc"], unit["yloc"] ] }
        .flat_map do |unit|
          at(unit["xloc"], unit["yloc"]).map do |sector|
            across, down = kind == "ship" && sector.glyph == SEA ? AT_SEA : UNIT_OFFSETS.fetch(kind)
            Unit.new(left: (sector.left + across).round(1), top: (sector.top + down).round(1),
                     kind: kind, owner: unit["owner"].to_i)
          end
        end
    end
  end

  # The capital of each country that still holds it.
  def capitals
    @capitals ||= nations.flat_map do |nation|
      at(nation["xcap"], nation["ycap"]).select { |sector| sector.owner == nation["cnum"].to_i }
        .map { |sector| Capital.new(left: sector.left, top: sector.top, owner: sector.owner) }
    end
  end

  # The name of each country that holds its capital, near it but not over the center
  # of a window.
  def names
    @names ||= begin
      spots = NameSpots.new(sectors, clear: @around) if capitals.any?
      called = countries.to_h { |country| [ country.number, country.name ] }
      capitals.map do |capital|
        left, top = spots.spot(called[capital.owner], capital.left, capital.top)
        Name.new(left: left, top: top, text: called[capital.owner], owner: capital.owner)
      end
    end
  end

  # Every country in play, in order of its number, with the sectors it holds
  # in the whole world.
  def countries
    @countries ||= begin
      held = Array(@state["sect"]).map { |record| record["owner"].to_i }.tally
      nations.map do |nation|
        number = nation["cnum"].to_i
        Country.new(number: number, name: nation["cname"], color: self.class.color(number), sectors: held.fetch(number, 0))
      end.sort_by(&:number)
    end
  end

  # The left, top, width and height of the drawing.
  def bounds
    return [ 0, 0, 0, 0 ] if sectors.empty?

    lefts = sectors.map(&:left).minmax
    tops = sectors.map(&:top).minmax
    [ lefts.first - STEP_X, tops.first - RADIUS,
      lefts.last - lefts.first + 2 * STEP_X, tops.last - tops.first + 2 * RADIUS ].map { |side| side.round(1) }
  end

  private

  # [x, y, record] for each sector shown. x and y are where it is drawn, which
  # in a window that crosses the world's edge isn't what the sector is called.
  def places
    return Array(@state["sect"]).map { |record| [ record["xloc"], record["yloc"], record ] }.sort_by { |x, y, _| [ y, x ] } unless @around

    records = Array(@state["sect"]).index_by { |record| [ record["xloc"], record["yloc"] ] }
    center_x, center_y = @around
    (-@size..@size).flat_map do |down|
      (-2 * @size..2 * @size).filter_map do |across|
        next if (across + down).odd?

        x, y = center_x + across, center_y + down
        record = records[wrap(x, y)]
        [ x, y, record ] if record
      end
    end
  end

  # Empire names sectors from minus half the world's size up to half of it.
  def wrap(x, y)
    return [ x, y ] unless @world

    [ x, y ].zip(@world).map { |at, size| (at + size / 2) % size - size / 2 }
  end

  def at(x, y)
    @by_name ||= sectors.group_by { |sector| [ sector.x, sector.y ] }
    @by_name.fetch([ x, y ], [])
  end

  def nations
    Array(@state["nat"]).reject { |nation| nation["cnum"].to_i.zero? || FinalStandings::NOT_PLAYING.include?(nation["stat"]) }
  end

  def left(x) = (x * STEP_X).round(1)
  def top(y) = (y * STEP_Y).round(1)

  def level(record, glyph)
    level = if record["owner"].to_i.positive? then (record["effic"].to_i + holdings(record)) / 2.0
    elsif glyph == SEA then (HIGHEST + record["elev"].to_i) / HIGHEST * 100
    else GROUND.sum { |resource| record[resource].to_i } / RICHEST.to_f
    end
    ((level / LEVEL_STEP).round * LEVEL_STEP).clamp(0, 100)
  end

  def holdings(record)
    HOLDINGS.sum { |item, (points, plenty)| points * Math.sqrt((record[item].to_i / plenty.to_f).clamp(0, 1)) }.clamp(0, 100)
  end
end
