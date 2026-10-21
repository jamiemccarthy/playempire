class AddChecklistDismissedAtToCountries < ActiveRecord::Migration[8.1]
  def change
    add_column :countries, :checklist_dismissed_at, :datetime
  end
end
