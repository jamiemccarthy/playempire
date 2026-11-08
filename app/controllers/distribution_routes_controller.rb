# The map's Distribution layer (R-129): each of the player's sectors that
# distributes to another, with the path Empire's own `bestpath` gives to its
# center, read live on the player's own session when the layer is chosen. The
# gateway gathers them in one request (Empire::DistributionView); `xdump sect`
# and `bestpath` cost no BTUs (D-58).
#
# The response is JSON: `{ "routes": [{ "x", "y", "dist_x", "dist_y", "path" }] }`,
# `path` being direction letters ending in "h" or null for no route; or
# `{ "routes": null }` when the routes couldn't be read (sanctuary, a question
# open, no reply in time), and the map then draws none.
class DistributionRoutesController < ApplicationController
  include EmpireSessionScoped
  include GatewayReadSlots

  rate_limit to: 6, within: 1.minute, name: "empire-distribution-routes",
             by: -> { @country.id }, with: -> { head :too_many_requests }

  rescue_from EmpireGateway::Error, with: :no_routes

  # GET /games/:game_name/distribution_routes
  def show
    render json: { routes: EmpireGateway.distribution(game: @game.name, session_id: @session.id) }
  end

  private

  def no_routes(error)
    Rails.logger.warn("[distribution-routes] #{error.class}: #{error.message}")
    render json: { routes: nil }
  end
end
