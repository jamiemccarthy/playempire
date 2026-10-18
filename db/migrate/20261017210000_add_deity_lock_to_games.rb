class AddDeityLockToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :deity_locked_until, :datetime
    add_column :games, :deity_lock_token, :string
  end
end
