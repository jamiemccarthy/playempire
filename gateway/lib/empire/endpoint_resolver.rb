require "monitor"

module Empire
  # Resolves which Empire server to connect to for a given game.
  #
  # Rails owns the map from game name to endpoint. The gateway asks once per
  # game and caches the answer, so adding a game does not need a gateway
  # restart. The cache is dropped when a connection to that server fails, so
  # the next attempt re-fetches — which matters when a game's container has
  # moved to a new host.
  #
  # If Rails is unreachable, the resolver falls back to the EMPIRE_SERVER_HOST
  # and EMPIRE_SERVER_PORT env vars, so the existing single-game setup keeps
  # working during the transition.
  class EndpointResolver
    include MonitorMixin

    Details = Struct.new(:host, :port, :deity_password, keyword_init: true)

    def initialize(rails_client:, logger: nil)
      super()
      @rails_client = rails_client
      @logger = logger
      @cache = {}
    end

    def resolve(game)
      synchronize do
        return @cache[game] if @cache.key?(game)
      end

      details = fetch(game) || fetch_from_env(game)
      return nil unless details

      synchronize { @cache[game] = details }
      details
    end

    # Drop the cached entry for a game, so the next resolve re-fetches from
    # Rails. Called when a connection to that server fails.
    def drop(game)
      synchronize { @cache.delete(game) }
    end

    private

    def fetch(game)
      return nil unless @rails_client

      data = @rails_client.fetch_connection(game:)
      return nil if data.nil?

      Details.new(
        host: data["host"],
        port: data["port"],
        deity_password: data["deity_password"]
      )
    rescue => error
      @logger&.warn("endpoint resolver: failed to fetch #{game}: #{error.class}")
      nil
    end

    def fetch_from_env(game)
      host = ENV["EMPIRE_SERVER_HOST"].to_s
      host = "127.0.0.1" if host.empty?
      port_str = ENV["EMPIRE_SERVER_PORT"].to_s
      port = port_str.empty? ? 6665 : Integer(port_str)
      @logger&.warn("endpoint resolver: using env defaults for #{game} (#{host}:#{port})")
      Details.new(host: host, port: port, deity_password: nil)
    end
  end
end
