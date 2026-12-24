# How a new game's land fits its world: whether fairland, Empire's world
# generator, can place that much land for each country (D-86).
#
# fairland puts each country's home island as far from the others as it can,
# grows them all to the same size, and never lets two come within two sectors
# of each other. When they don't fit it tries ten times and gives up, and the
# game never finishes setting up. How much fits depends on the world's
# sectors per country, and is a smaller share of a crowded world, where more
# of each country's share goes to the sea around its island.
#
# The new-game form makes the same calculation in the browser
# (app/javascript/controllers/world_land_controller.js), from the same
# constants.
class WorldLand
  # [T] The most land per country is (SPACING * sqrt(world sectors per
  # country) - SHORE) ** 2. Fitted to fairland's own results: 7,540 worlds
  # built exactly at this limit, 16×16 to 128×128 with 1 to 20 countries and
  # sides within a factor of two, all succeeded (2026-12-21).
  SPACING = 0.88
  SHORE = 2.3

  # [T] A world taller than it is wide holds less. Empire numbers columns by
  # twos, so a 64×32 world is about square and a 32×64 one is a narrow strip,
  # where fairland can't spread the capitals as well. This much of SPACING is
  # lost for each time the width fits into the height beyond the first.
  TALL_LOSS = 0.18

  # [T] Every small island takes room for at least this many sectors, however
  # few it has, because of the shore around it. With that, 4,600 worlds at the
  # limit all succeeded, with up to six small islands of 1 to 6 sectors for
  # each country and coasts up to 50% jagged (2026-12-24). Much more jagged
  # coasts than that need more room than this allows them.
  ISLAND_ROOM = 4

  def initialize(world_x:, world_y:, num_countries:, islands: GameOptions::DEFAULTS[:islands_per_country],
                 island_size: GameOptions::DEFAULTS[:island_size])
    @world_x = world_x
    @world_y = world_y
    @num_countries = num_countries
    @islands = islands
    @island_size = island_size
  end

  # Half of all x,y pairs are sectors: only those where x + y is even.
  def world_sectors = @world_x * @world_y / 2

  # The most sectors of land per country fairland reliably places; 0 when
  # there is no room at all.
  def largest_per_country
    root = SPACING * shape * Math.sqrt(@world_x * @world_y / 2.0 / @num_countries) - SHORE
    return 0 unless root.positive?

    [ (root**2).floor - @islands * [ ISLAND_ROOM - @island_size, 0 ].max, 0 ].max
  end

  private

  def shape
    @world_y > @world_x ? 1 - TALL_LOSS * (@world_y.fdiv(@world_x) - 1) : 1
  end
end
