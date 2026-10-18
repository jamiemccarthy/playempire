class AddStatusBeforeStopToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :status_before_stop, :string
    add_check_constraint :games, "status_before_stop IN ('pending', 'running')",
                         name: "games_status_before_stop_values", validate: false
  end
end
