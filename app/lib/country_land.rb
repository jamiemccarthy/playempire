# One country's share of a world's land (D-86, D-95), divided as fairland,
# Empire's world generator, divides it: `sectors` in all, of which `islands`
# small islands get about `island_size` each and the home island the rest.
# Every home island is the same size and has the same number of mountains.
CountryLand = Data.define(:sectors, :islands, :island_size, :mountain_percent) do
  def small_islands = islands * island_size
  def home_island = sectors - small_islands

  # fairland makes this many of an island's sectors mountains, rounding down.
  def mountains = home_island * mountain_percent / 100
end
