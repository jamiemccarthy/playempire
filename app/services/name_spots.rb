# Where to write each country's name on a map of the world: in the sea, as near
# its capital as it fits, or over as little land as possible where it can't.
#
# A spot depends only on the coastline, the capital's place and the name's
# length. None of them changes from turn to turn while a country keeps its
# capital, so a name stays put through a replay whatever happens around it.
#
# The map is divided among its large landmasses, each part being nearest to one
# of them, and a name stays in the part its capital is in. So it isn't taken
# for a neighbor's, and two names can't overlap unless their capitals share a
# part.
#
# A place here is [column, row], counted in WorldPicture's STEP_X and STEP_Y.
class NameSpots
  # In WorldPicture's units: a letter, and the room left at each end of a name.
  LETTER_WIDTH = 4.8
  MARGIN = 3

  # A landmass at least this share of the largest one's size has a part of the
  # map to itself. Smaller ones are islets that belong to whoever is nearest.
  LARGE = 0.5

  NEIGHBORS = [ [ -2, 0 ], [ 2, 0 ], [ -1, -1 ], [ 1, -1 ], [ -1, 1 ], [ 1, 1 ] ].freeze

  # `sectors` are a WorldPicture's. `clear` is a place no name covers unless it
  # has nowhere else to go: the center of a window, the sector it is there to show.
  def initialize(sectors, clear: nil)
    @clear = clear
    @sea = sectors.to_h { |sector| [ place(sector.left, sector.top), sector.sea ] }
    @spots = {}
  end

  # The [left, top] of the middle of the name, which is the center of a hex.
  # `left` and `top` are the center of the capital's.
  def spot(name, left, top)
    @spots[[ name.to_s.length, left, top ]] ||= begin
      column, row = find(name.to_s.length * LETTER_WIDTH / 2 + MARGIN, place(left, top))
      [ (column * WorldPicture::STEP_X).round(1), (row * WorldPicture::STEP_Y).round(1) ]
    end
  end

  private

  def place(left, top) = [ (left / WorldPicture::STEP_X).round, (top / WorldPicture::STEP_Y).round ]

  # `reach` is how far the name goes either side of its middle.
  def find(reach, capital)
    # A name is no taller than the straight sides of a hex, so it touches only
    # the hexes of the row it is in, these many columns away.
    touched = (0..(reach / WorldPicture::STEP_X + 1).ceil - 1).step(2).flat_map { |columns| [ columns, -columns ] }.uniq
    inside = parts.filter_map { |place, part| place if part == parts[capital] }
    inside = inside.reject { |place| covers_clear?(place, touched) }.presence || inside
    fitting = inside.select { |place| fits?(place, reach, touched, parts[capital]) }

    (fitting.presence || inside).min_by do |column, row|
      [ touched.count { |across| @sea[[ column + across, row ]] == false },
        Math.hypot((column - capital.first) * WorldPicture::STEP_X, (row - capital.last) * WorldPicture::STEP_Y) ]
    end
  end

  def covers_clear?((column, row), touched)
    @clear.present? && row == @clear.last && touched.include?(@clear.first - column)
  end

  # Whether the name stays on the map, and in its own part of it.
  def fits?((column, row), reach, touched, part)
    columns = reach / WorldPicture::STEP_X
    column - columns >= edges.first - 1 && column + columns <= edges.last + 1 &&
      touched.all? { |across| [ nil, part ].include?(parts[[ column + across, row ]]) }
  end

  def edges = @edges ||= @sea.keys.map(&:first).minmax

  # Every place's landmass or, for sea and islets, the large one nearest to it.
  def parts
    @parts ||= begin
      masses = landmasses
      large = masses.select { |mass| mass.size >= masses.map(&:size).max * LARGE }
      from = large.each_with_index.flat_map { |mass, number| mass.map { |place| [ place, number ] } }.to_h
      # A map with no land is all one part.
      from.empty? ? @sea.transform_values { 0 } : spread(from, @sea)
    end
  end

  def landmasses
    left_over = @sea.reject { |_, sea| sea }
    masses = []
    while (first = left_over.first)
      masses << spread({ first.first => true }, left_over).keys
      masses.last.each { |place| left_over.delete(place) }
    end
    masses
  end

  # Gives each place that can be reached from the given ones, stepping only on
  # places in `through`, the value of the nearest of them.
  def spread(values, through)
    values = values.dup
    queue = values.keys
    queue.each do |column, row|
      NEIGHBORS.each do |across, down|
        neighbor = [ column + across, row + down ]
        next if values.key?(neighbor) || !through.key?(neighbor)

        values[neighbor] = values[[ column, row ]]
        queue << neighbor
      end
    end
    values
  end
end
