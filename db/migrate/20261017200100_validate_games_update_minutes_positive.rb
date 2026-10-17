class ValidateGamesUpdateMinutesPositive < ActiveRecord::Migration[8.1]
  def change
    validate_check_constraint :games, name: "games_update_minutes_positive"
  end
end
