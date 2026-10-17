class AddConnectionDetailsToGames < ActiveRecord::Migration[8.1]
  def change
    # Where the gateway finds this game's Empire server; it asks Rails for
    # them per game. Nullable: when empty, Game#empire_host_or_default falls
    # back to config.x.empire_default_host (127.0.0.1 locally, none in
    # production), and GameOrchestrator sets them when it creates a container.
    add_column :games, :empire_host, :string
    add_column :games, :empire_port, :integer

    # The Docker container name of this game's Empire server. Used by the
    # app's container management (D-20) and by the reconciler. Nullable for
    # the same reason as the columns above.
    add_column :games, :container_name, :string
  end
end
