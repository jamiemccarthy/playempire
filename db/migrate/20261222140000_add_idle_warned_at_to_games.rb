class AddIdleWarnedAtToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :idle_warned_at, :datetime
  end
end
