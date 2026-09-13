class AddStandingsToGames < ActiveRecord::Migration[8.1]
  def change
    # The final standings when a game finishes: an array of
    # { country_number, country_name, sectors, tech, money, ... }
    # captured at the moment of finishing. Null until the game ends.
    # JSONB rather than a separate table because it is written once,
    # read whole, and never queried by field.
    add_column :games, :standings, :jsonb, default: nil
  end
end
