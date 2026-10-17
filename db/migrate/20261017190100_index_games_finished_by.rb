class IndexGamesFinishedBy < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :games, :finished_by_id, algorithm: :concurrently
  end
end
