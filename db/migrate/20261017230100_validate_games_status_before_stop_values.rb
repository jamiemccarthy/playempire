class ValidateGamesStatusBeforeStopValues < ActiveRecord::Migration[8.1]
  def change
    validate_check_constraint :games, name: "games_status_before_stop_values"
  end
end
