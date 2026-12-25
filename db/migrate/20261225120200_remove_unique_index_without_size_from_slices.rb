class RemoveUniqueIndexWithoutSizeFromSlices < ActiveRecord::Migration[8.1]
  def change
    remove_index :slices, %i[game_id centre_x centre_y turn_from turn_to], unique: true,
                 name: "idx_on_game_id_centre_x_centre_y_turn_from_turn_to_3fdabe4dc9"
  end
end
