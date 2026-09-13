class AddTurnAndNextUpdateAtToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :turn, :integer
    add_column :games, :next_update_at, :datetime
  end
end
