class AddStartsAtAndEndsAtToGames < ActiveRecord::Migration[8.1]
  def change
    # When this game's first update should happen. Nil means updates start
    # immediately (the schedule is `every N minutes` with no start time).
    # Set by GameOptions when the game is created, read by the countdown
    # (Phase U).
    add_column :games, :starts_at, :datetime

    # When the scheduled end happens. Nil means no scheduled end. Set by
    # GameOptions, read by GameEnder's "scheduled" ending rule (Phase Z).
    add_column :games, :ends_at, :datetime
  end
end
