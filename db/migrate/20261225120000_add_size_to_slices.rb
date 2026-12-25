class AddSizeToSlices < ActiveRecord::Migration[8.1]
  # 5 is the size every slice had.
  def change
    add_column :slices, :size, :integer, default: 5, null: false
  end
end
