class AddFinishedByToGames < ActiveRecord::Migration[8.1]
  def change
    # The admin who declared the game finished; nil for an ending the
    # evaluator recorded. The index and the key's validation follow in their
    # own migrations.
    add_column :games, :finished_by_id, :bigint
    add_foreign_key :games, :users, column: :finished_by_id, on_delete: :nullify, validate: false
  end
end
