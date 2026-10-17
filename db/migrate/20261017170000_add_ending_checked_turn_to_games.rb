class AddEndingCheckedTurnToGames < ActiveRecord::Migration[8.1]
  def change
    # The last turn the last_standing ending rule read the world for, so the
    # once-a-minute evaluation reads it once per update.
    add_column :games, :ending_checked_turn, :integer
  end
end
