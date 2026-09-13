class AddConnectionDetailsToGames < ActiveRecord::Migration[8.1]
  def change
    # Where the gateway finds this game's Empire server. Nullable so the
    # existing single game keeps working: the gateway falls back to its
    # EMPIRE_SERVER_HOST / EMPIRE_SERVER_PORT env vars when these are nil,
    # and Phase S sets them when it creates a container per game.
    add_column :games, :empire_host, :string
    add_column :games, :empire_port, :integer

    # The Docker container name of this game's Empire server. Used by the
    # container manager (Phase S) and by the reconciler. Nullable for the
    # same reason as the columns above.
    add_column :games, :container_name, :string
  end
end
