class AddUniqueIndexWithSizeToSlices < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :slices, %i[game_id centre_x centre_y size turn_from turn_to], unique: true,
              name: "index_slices_on_game_window_and_turns", algorithm: :concurrently
  end
end
