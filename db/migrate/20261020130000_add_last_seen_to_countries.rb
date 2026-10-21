class AddLastSeenToCountries < ActiveRecord::Migration[8.1]
  def change
    add_column :countries, :last_seen_turn, :integer
    add_column :countries, :last_seen_at, :datetime
  end
end
