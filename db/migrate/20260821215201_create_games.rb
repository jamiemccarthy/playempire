class CreateGames < ActiveRecord::Migration[8.1]
  def change
    create_table :games do |t|
      # What the gateway calls this game, and what appears in its URLs. One
      # Empire server process per game, so this identifies a container too.
      t.string :name, null: false

      t.string :status, null: false, default: "pending"

      # The settings this game's econfig is rendered from. They belong to the
      # game rather than to the deployment: two games on the same host can have
      # different worlds and different pacing.
      t.integer :world_x, null: false, default: 64
      t.integer :world_y, null: false, default: 32
      t.integer :etu_per_update, null: false, default: 60
      t.integer :max_btus, null: false, default: 640

      # Empire's compiled-in default is on, which makes BTUs unlimited and
      # shows every player who else is connected. Default off here so that a
      # game created without a choice gets the ordinary rules.
      t.boolean :blitz, null: false, default: false

      t.timestamps
    end

    add_index :games, :name, unique: true
  end
end
