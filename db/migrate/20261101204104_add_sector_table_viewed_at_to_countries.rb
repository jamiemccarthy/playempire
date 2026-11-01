class AddSectorTableViewedAtToCountries < ActiveRecord::Migration[8.1]
  def change
    add_column :countries, :sector_table_viewed_at, :datetime
  end
end
