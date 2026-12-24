# Rendering for a finished game's page: the final world, and who ended up
# ahead. Standings are ranked by sectors owned at the final snapshot, leading
# country first — the server itself has no notion of a winner, so "first" is
# simply "holds the most land when the game ends" (D-33).
module GamesHelper
  # What land each country got, from a CountryLand.
  def country_land_in_words(land)
    home = "a #{land.home_island}-sector home island"
    home += " with #{pluralize(land.mountains, 'mountain')}" if land.mountains.positive?
    small = "#{pluralize(land.islands, 'small island')} of about #{pluralize(land.island_size, 'sector')}" if land.islands.positive?
    "#{pluralize(land.sectors, 'sector')} per country: #{[ home, small ].compact.join(', and ')}"
  end

  # Standings for a finished game: each country's name, number, and sector
  # count, ranked by sectors owned at the final snapshot. Falls back to the
  # standings recorded at finish time when no snapshot is available.
  def ranked_standings(game, final_state)
    if final_state
      counts = sector_counts(final_state)
      names = owner_names(final_state)
      counts.map do |number, sectors|
        { number: number, name: names[number], sectors: sectors }
      end.sort_by { |entry| -entry[:sectors] }
    else
      Array(game&.standings).map { |entry| entry.symbolize_keys }
    end
  end

  # Sector ownership totals, keyed by country number, from a reconstructed
  # world state's `sect` table. Unclaimed sectors (owner 0) are excluded.
  def sector_counts(state)
    Array(state["sect"]).each_with_object(Hash.new(0)) do |sect, counts|
      owner = sect["owner"].to_i
      counts[owner] += 1 if owner.positive?
    end
  end

  # A country number → country name map from a reconstructed `nat` table, to
  # name each standings entry.
  def owner_names(state)
    Array(state["nat"]).to_h { |nat| [ nat["cnum"].to_i, nat["cname"] ] }
  end

  # A country number → player display name map, to name each player beside
  # their country once the game is over (D-69). A country with no player, or
  # a player with no display name, is left out.
  def player_names(game)
    game.countries.includes(:user).to_h { |country| [ country.number, country.user&.display_name ] }.compact
  end
end
