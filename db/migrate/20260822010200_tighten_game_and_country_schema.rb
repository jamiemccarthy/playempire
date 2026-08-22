class TightenGameAndCountrySchema < ActiveRecord::Migration[8.1]
  def change
    # `t.references :game` made this, and the unique index on [game_id, name]
    # added afterwards starts with the same column, so Postgres can already
    # answer everything the single-column one could.
    remove_index :countries, :game_id, name: "index_countries_on_game_id"

    # The models validate all four as positive integers. Say the same thing in
    # the schema, so a bad value cannot arrive through a path that skips
    # validation — a migration, a console, `update_column`.
    #
    # Added unvalidated and validated in the next migration, which is the form
    # that does not hold a lock while Postgres reads every existing row.
    add_check_constraint :games, "world_x > 0", name: "games_world_x_positive", validate: false
    add_check_constraint :games, "world_y > 0", name: "games_world_y_positive", validate: false
    add_check_constraint :games, "etu_per_update > 0",
                         name: "games_etu_per_update_positive", validate: false
    add_check_constraint :games, "max_btus > 0", name: "games_max_btus_positive", validate: false
  end
end
