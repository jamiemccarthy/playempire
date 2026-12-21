class ValidatePlayerGameCreationConstraints < ActiveRecord::Migration[8.1]
  def change
    validate_foreign_key :games, :users, column: :created_by_id
    validate_check_constraint :users, name: "users_max_pending_or_running_games_non_negative"
  end
end
