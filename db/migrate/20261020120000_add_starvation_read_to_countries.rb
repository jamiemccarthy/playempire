class AddStarvationReadToCountries < ActiveRecord::Migration[8.1]
  def change
    add_column :countries, :starvation_output, :text
    add_column :countries, :starvation_turn, :integer
    add_column :countries, :starvation_read_at, :datetime
  end
end
