class AllowUnclaimedCountries < ActiveRecord::Migration[8.1]
  def change
    # Countries exist from the moment the world does: fairland decides how many
    # continents there are and where each capital goes, and setting the game up
    # creates one country per capital. A player claims one afterwards, so until
    # then there is nobody to point at.
    #
    # The unique index on [game_id, user_id] still holds — Postgres counts two
    # NULLs as different values, so any number of countries can be unclaimed
    # while a user still gets at most one per game.
    change_column_null :countries, :user_id, true
    add_column :countries, :claimed_at, :datetime
  end
end
