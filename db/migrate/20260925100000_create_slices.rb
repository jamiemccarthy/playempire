class CreateSlices < ActiveRecord::Migration[8.1]
  def change
    create_table :slices do |t|
      t.references :game, null: false, foreign_key: true, index: false
      t.integer :centre_x, null: false
      t.integer :centre_y, null: false
      t.integer :turn_from, null: false
      t.integer :turn_to, null: false
      t.timestamps

      # The (game, window, time range) tuple is the cache key for the animated
      # GIF: the same slice is requested repeatedly and rendered once.
      t.index [ :game_id, :centre_x, :centre_y, :turn_from, :turn_to ], unique: true
    end
  end
end
