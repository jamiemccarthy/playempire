# The Empire client library the gateway is built from.
#
# It loads no Rails. The gateway ships inside the Rails image and runs as a
# separate process, and everything it exchanges with Rails goes over HTTP as
# JSON, so nothing here may depend on the application being loaded.
require_relative "empire/protocol"
require_relative "empire/connection"
require_relative "empire/session"
require_relative "empire/interceptions"
require_relative "empire/trace"
require_relative "empire/sanctuary_blocked"
require_relative "empire/xdump"
require_relative "empire/map"
require_relative "empire/sector_map"
require_relative "empire/sector_map_view"
require_relative "empire/nation_view"
require_relative "empire/distribution_view"
require_relative "empire/relations_view"
require_relative "empire/player_relations_view"
require_relative "empire/news_view"
require_relative "empire/registry"
require_relative "empire/rails_client"
require_relative "empire/endpoint_resolver"
require_relative "empire/output_handler"
require_relative "empire/api"

module Empire
  DEFAULT_PORT = 6665
end
