class AddReminderOffsetToGames < ActiveRecord::Migration[8.1]
  def change
    add_column :games, :reminder_offset_minutes, :integer, default: 1440, null: false
  end
end
