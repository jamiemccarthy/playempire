class AddSetupToGamesAndCountries < ActiveRecord::Migration[8.1]
  def change
    # POGO's password. Empire ships it as the well-known "peter", so the first
    # thing setup does is replace it; this is where the replacement lives.
    # Nullable because a game that has not been set up yet has none.
    add_column :games, :deity_password, :text
    add_column :games, :set_up_at, :datetime

    # Where fairland put this country's capital. Only the newcap_script it
    # wrote records the choice, so copying it here is what lets the app say
    # afterwards what it asked for.
    add_column :countries, :capital_x, :integer
    add_column :countries, :capital_y, :integer
  end
end
