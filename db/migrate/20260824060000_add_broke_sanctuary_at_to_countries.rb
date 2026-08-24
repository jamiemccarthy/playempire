class AddBrokeSanctuaryAtToCountries < ActiveRecord::Migration[8.1]
  def change
    # Set the first time the server confirms this country left sanctuary —
    # see SanctuaryBreakCapture. Nil means it is still sanctuary-only, where
    # `xdump sect`, `map` and `bmap` all refuse it.
    add_column :countries, :broke_sanctuary_at, :datetime
  end
end
