# A history of game container crashes that Docker's restart policy brought
# back, for the weekly admin summary (D-73). Docker keeps only a running count,
# which it resets when a container is started by request.
class CreateContainerRestarts < ActiveRecord::Migration[8.1]
  def change
    create_table :container_restarts do |t|
      t.references :game, null: false, foreign_key: true, index: false
      t.integer :restart_count, null: false
      t.integer :restarts, null: false
      t.datetime :created_at, null: false
      t.check_constraint "restart_count >= 0", name: "container_restarts_restart_count_non_negative"
      t.check_constraint "restarts >= 0", name: "container_restarts_restarts_non_negative"
    end
    add_index :container_restarts, [ :game_id, :created_at ]
  end
end
