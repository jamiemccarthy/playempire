class IndexUsersOnLowerDisplayName < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  # Display names are unique regardless of case, so "Ada" and "ada" can't both exist.
  def change
    add_index :users, "lower(display_name)", unique: true, name: "index_users_on_lower_display_name",
                                              algorithm: :concurrently
  end
end
