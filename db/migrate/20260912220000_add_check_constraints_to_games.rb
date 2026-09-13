class AddCheckConstraintsToGames < ActiveRecord::Migration[8.1]
  def change
    safety_assured do
      add_check_constraint :games, "empire_port > 0 AND empire_port < 65536",
                           name: "games_empire_port_range",
                           validate: false
      add_check_constraint :games, "reminder_offset_minutes >= 0",
                           name: "games_reminder_offset_minutes_non_negative",
                           validate: false
    end
  end
end
