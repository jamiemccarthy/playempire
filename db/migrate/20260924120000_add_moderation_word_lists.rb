# Word-list moderation (D-41). `serious_matches` records each time a message
# stores a word from the non-switchable serious list, so an admin can find it
# even though nothing is ever auto-deleted — the raw body stays, only the
# rendering masks it. `mask_language` on users is the per-player switch for
# the separately-curated replaceable list, on by default.
class AddModerationWordLists < ActiveRecord::Migration[8.1]
  def change
    create_table :serious_matches do |t|
      # No single-column game_id index: the (game_id, created_at) index below
      # leads with game_id, so the bare lookup is covered by it.
      t.references :game, null: false, foreign_key: true, index: false
      t.references :message, null: false, foreign_key: true
      t.string :word, null: false
      t.timestamps

      t.index [ :game_id, :created_at ]
    end

    add_column :users, :mask_language, :boolean, null: false, default: true
  end
end
