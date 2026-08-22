class ValidateGameCheckConstraints < ActiveRecord::Migration[8.1]
  def change
    validate_check_constraint :games, name: "games_world_x_positive"
    validate_check_constraint :games, name: "games_world_y_positive"
    validate_check_constraint :games, name: "games_etu_per_update_positive"
    validate_check_constraint :games, name: "games_max_btus_positive"
  end
end
