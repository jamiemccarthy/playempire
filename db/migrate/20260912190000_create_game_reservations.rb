class CreateGameReservations < ActiveRecord::Migration[8.1]
  def change
    create_table :game_reservations do |t|
      t.references :game, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :country_name, limit: 19, null: false
      t.datetime :reminded_at
      t.datetime :cancelled_at
      t.timestamps
    end

    # A player may have one active reservation per game. A cancelled
    # reservation frees the slot so they can reserve again, so the unique
    # constraint is partial — only rows where cancelled_at IS NULL.
    add_index :game_reservations, [ :game_id, :user_id ],
              unique: true,
              where: "cancelled_at IS NULL",
              name: "index_game_reservations_active_unique"

    add_index :game_reservations, :cancelled_at
  end
end
