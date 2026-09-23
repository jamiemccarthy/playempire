class CreateWorldSnapshots < ActiveRecord::Migration[8.1]
  def change
    create_table :world_snapshots do |t|
      t.references :game, null: false, foreign_key: true, index: false
      t.integer :turn, null: false
      t.datetime :captured_at, null: false
      t.integer :kind, null: false, default: 0
      t.binary :data, null: false
      t.timestamps

      t.index [ :game_id, :turn ], unique: true
      t.index [ :game_id, :kind, :turn ]
    end
  end
end
