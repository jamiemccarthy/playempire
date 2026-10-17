class AddUpdateMinutesToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :update_minutes, :integer
    add_check_constraint :games, "update_minutes > 0", name: "games_update_minutes_positive", validate: false
  end
end
