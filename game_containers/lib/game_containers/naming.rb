module GameContainers
  # The prefix for container and volume names.
  NAME_PREFIX = "playempire-game".freeze

  # The port Empire listens on inside every game container.
  EMPIRE_PORT = 6665

  # In development, a game's Empire port on 127.0.0.1 is this plus its id.
  DEV_PORT_BASE = 20_000

  # The full container name for a game, using its numeric primary key:
  # playempire-game-<id>. Its volumes add a suffix: playempire-game-<id>-data,
  # and so on.
  def self.container_name(game_id) = "#{NAME_PREFIX}-#{game_id}"

  # The game id in a name `container_name` gave, or nil for any other name.
  def self.game_id_from(container_name)
    match = container_name.to_s.match(/\A#{NAME_PREFIX}-(\d+)\z/o)
    match && Integer(match[1], 10)
  end

  # The Docker network game containers join, or nil to publish a port instead.
  def self.container_network
    network = ENV["EMPIRE_CONTAINER_NETWORK"].to_s
    network.empty? ? nil : network
  end

  # Where the gateway reaches a game's Empire server: [host, port]. On a
  # container network (production: playempire-games, which only the gateway
  # shares), the container's name on that network. Without one (development,
  # where the gateway runs on the host), the port the container publishes on
  # 127.0.0.1.
  def self.endpoint_for(game_id)
    if container_network
      [ container_name(game_id), EMPIRE_PORT ]
    else
      [ "127.0.0.1", DEV_PORT_BASE + game_id ]
    end
  end
end
