class AddRenamedAtToCountries < ActiveRecord::Migration[8.1]
  def change
    # Set the first time a claimed country uses its one free rename — see
    # CountryRename. Nil means the rename is still available.
    add_column :countries, :renamed_at, :datetime
  end
end
