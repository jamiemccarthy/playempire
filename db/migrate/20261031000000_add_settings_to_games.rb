# Free-form per-game settings that change how the game plays (D-71), starting
# with whether the game uses food. Game reads each one with its own default.
class AddSettingsToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :settings, :jsonb, default: {}, null: false
  end
end
