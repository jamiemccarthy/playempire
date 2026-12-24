# A game's whole life as a movie: what its map showed at each captured turn,
# and the headlines of what changed. world_movie_controller.js plays it over
# the map already on the page.
#
# Only differences are kept. The first frame has every sector, and each later
# one the sectors that look different; units and names are given when any of
# them changed. A sector is [x, y, glyph, owner, efficiency, level], a unit
# [left, top, kind, owner] and a name [left, top, country], placed and
# brightened as WorldPicture has them. A country is called by the name it ended
# with throughout, so its place on the map suits that one.
#
# A headline is a list of pieces, each a string or the number of a country.
class WorldMovie
  # Raise it when the shape of the movie changes, so no cached one is used.
  VERSION = 1
  MOST_HEADLINES = 3
  FIRSTS = {
    "ship" => "launches its first ship", "plane" => "flies its first plane",
    "land" => "raises its first army", "nuke" => "builds its first nuclear weapon"
  }.freeze

  # The movie as JSON. A finished game's never changes, so it is made once.
  def self.json(game)
    return new(game).to_h.to_json unless game.finished?

    Rails.cache.fetch([ "world-movie", VERSION, game.id, WorldSnapshot.last_turn(game) ]) { new(game).to_h.to_json }
  end

  def initialize(game)
    @game = game
  end

  def to_h
    frames = []
    before = nil
    @spots = nil
    @called = final_names
    @have_built = FIRSTS.keys.index_with { Set.new }

    WorldSnapshot.each_state(game: @game) do |snapshot, state|
      now = look(state)
      frames << frame(snapshot, before, now)
      before = now
    end
    { countries: before ? before[:picture].countries.to_h { |country| [ country.number, country.to_h.slice(:name, :color) ] } : {},
      frames: frames }
  end

  private

  def look(state)
    picture = WorldPicture.new(state)
    {
      state: state, picture: picture,
      sectors: picture.sectors.to_h { |sector| [ [ sector.x, sector.y ], [ sector.glyph, sector.owner, sector.efficiency, sector.level ] ] },
      units: picture.units.map { |unit| [ unit.left, unit.top, unit.kind, unit.owner ] },
      names: names(picture),
      nations: Array(state["nat"]).index_by { |nation| nation["cnum"].to_i }
    }
  end

  # The coastline is the same all game, so it is looked at once.
  def names(picture)
    @spots ||= NameSpots.new(picture.sectors)
    picture.capitals.map { |capital| [ *@spots.spot(@called[capital.owner], capital.left, capital.top), capital.owner ] }
  end

  def final_names
    turn = WorldSnapshot.last_turn(@game)
    return {} unless turn

    WorldPicture.new(WorldSnapshot.reconstruct(game: @game, turn: turn)).countries.to_h { |country| [ country.number, country.name ] }
  end

  def frame(snapshot, before, now)
    changed = now[:sectors].reject { |place, sector| before && before[:sectors][place] == sector }
    frame = { turn: snapshot.turn, at: snapshot.captured_at.utc.iso8601,
              sectors: changed.map { |place, sector| place + sector } }
    frame[:units] = now[:units] unless before && before[:units] == now[:units]
    frame[:names] = now[:names] unless before && before[:names] == now[:names]
    firsts = first_units(now)
    news = before ? headlines(before, now) + firsts : []
    frame[:news] = news.first(MOST_HEADLINES) if news.any?
    frame
  end

  # The most important first.
  def headlines(before, now)
    changes = now[:sectors].filter_map do |place, (_, owner)|
      was = before[:sectors][place]&.at(1)
      [ was, owner ] if was && was != owner
    end.tally
    held = [ before, now ].map { |look| look[:picture].countries.to_h { |country| [ country.number, country.sectors ] } }

    beaten(*held) + lost_capitals(before, now) + broken_sanctuaries(before, now) + land_news(changes)
  end

  def beaten(held_before, held_now)
    held_before.select { |number, sectors| sectors.positive? && held_now[number].to_i.zero? }
               .map { |number, _| [ number, " loses its last sector" ] }
  end

  def lost_capitals(before, now)
    before[:nations].filter_map do |number, nation|
      place = nation.values_at("xcap", "ycap")
      taker = now[:sectors][place]&.at(1).to_i
      next unless before[:sectors][place]&.at(1) == number && ![ 0, number ].include?(taker)

      [ taker, " takes the capital of ", number ]
    end
  end

  def broken_sanctuaries(before, now)
    now[:nations].filter_map do |number, nation|
      if before[:nations].dig(number, "stat") == "sanctuary" && nation["stat"] == "active"
        [ number, " breaks sanctuary" ]
      end
    end
  end

  def land_news(changes)
    changes.sort_by { |(was, _), sectors| [ was.zero? ? 1 : 0, -sectors ] }.map do |(was, owner), sectors|
      land = "#{sectors} #{'sector'.pluralize(sectors)}"
      if was.zero? then [ owner, " claims #{land}" ]
      elsif owner.zero? then [ was, " loses #{land}" ]
      else [ owner, " takes #{land} from ", was ]
      end
    end
  end

  def first_units(now)
    FIRSTS.flat_map do |table, words|
      builders = Array(now[:state][table]).map { |unit| unit["owner"].to_i }.uniq.select(&:positive?)
      builders.select { |number| @have_built[table].add?(number) }.map { |number| [ number, " #{words}" ] }
    end
  end
end
