class AddEndingRulesToGames < ActiveRecord::Migration[8.1]
  def change
    # How this game ends. One of Game::ENDING_RULES: "scheduled" (the
    # schedule's `until T` fires), "last_standing" (one country holds all
    # remaining sectors), or "admin_declared" (an admin ends it). Nullable
    # because existing games were created before the field existed.
    add_column :games, :ending_rule, :string

    # When the game was finished, and why in free text. A finishing is a
    # recorded event, not just a status change — game references in forum
    # posts and the standings snapshot both depend on this.
    add_column :games, :finished_at, :datetime
    add_column :games, :ending_reason, :string
  end
end
