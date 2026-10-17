class AddLastUpdateAtToGames < ActiveRecord::Migration[8.1]
  def change
    # When the game's latest update ran, as the status refresh saw the turn
    # advance. next_update_at always names the following one.
    add_column :games, :last_update_at, :datetime
  end
end
