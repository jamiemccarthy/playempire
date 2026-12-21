class AddPlayerGameCreationColumns < ActiveRecord::Migration[8.1]
  def change
    # The user who created the game, an admin or a player (D-85); nil for
    # games created before this was recorded. The index and the validations
    # follow in their own migrations.
    add_column :games, :created_by_id, :bigint
    add_foreign_key :games, :users, column: :created_by_id, on_delete: :nullify, validate: false

    # How many pending or running games this user may have created at once
    # (D-85). Changed per user from the Rails console.
    add_column :users, :max_pending_or_running_games, :integer, default: 2, null: false
    add_check_constraint :users, "max_pending_or_running_games >= 0",
                         name: "users_max_pending_or_running_games_non_negative", validate: false
  end
end
