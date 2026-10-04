module Internal
  # Serves per-game connection details and capital lists to the gateway
  # process.
  #
  # The gateway asks these endpoints when it opens a session for a game it has
  # not seen before (connection details) and when it sets a game up (capital
  # list). This is what makes a second Game row a second real game rather than
  # a second name for the same container: the gateway no longer reads a single
  # host and port from its environment, it asks Rails per game.
  #
  # Like EmpireOutputsController, this descends from ActionController::API
  # rather than ApplicationController, so the launch gate and browser
  # requirements do not apply to a server-to-server call.
  class GamesController < ActionController::API
    include GatewayAuthentication

    before_action :authenticate_gateway

    # GET /internal/games/:game_name/connection
    #
    # Returns the host, port, and deity password the gateway needs to open a
    # session for this game. The deity password is included so the gateway can
    # run setup commands without a second round trip; it is encrypted at rest
    # and only decrypted for this call, which never reaches anything but the
    # gateway on the private network.
    #
    # Answers 503 with an error naming the game when it has no host recorded
    # and the environment supplies no default (production). The gateway logs
    # that error, which is where to look when a game cannot be played.
    def connection
      game = Game.find_by(name: params[:game_name])
      return head :not_found if game.nil?

      host = game.empire_host_or_default
      if host.nil?
        return render json: { error: "game #{game.name} has no empire_host; set it to its Empire server's container name" },
                      status: :service_unavailable
      end

      render json: {
        name: game.name,
        host: host,
        port: game.empire_port_or_default,
        deity_password: game.deity_login_password,
        blitz: game.blitz,
        world_x: game.world_x,
        world_y: game.world_y,
        etu_per_update: game.etu_per_update,
        max_btus: game.max_btus
      }
    end

    # GET /internal/games/:game_name/capitals
    #
    # Returns the capital positions for this game's countries, from Postgres.
    # The gateway asks this when setting a game up. For a game that is already
    # set up, the capitals come from the countries table; for one that is not,
    # this returns 404 and the gateway falls back to reading fairland's
    # newcap_script file.
    def capitals
      game = Game.find_by(name: params[:game_name])
      return head :not_found if game.nil?
      return head :not_found unless game.set_up?

      capitals = game.countries.order(:number).map do |country|
        { number: country.number, x: country.capital_x, y: country.capital_y }
      end

      render json: { capitals: capitals }
    end
  end
end
