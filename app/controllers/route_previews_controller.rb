# The route preview for a clicked destination (R-75, D-46): asks Empire's own
# `bestpath <from> <to>` on the player's session and returns the direction
# letters, which the command line then holds for the player to read, edit and
# send (D-57). `bestpath` costs no BTUs (D-58).
#
# The response is JSON: `{ "path": "jjnh" }`, or `{ "path": null }` when Empire
# offers no route (not owned, no owned path, a question open, no reply in time).
# The browser then inserts the bare coordinate instead.
class RoutePreviewsController < ApplicationController
  include EmpireSessionScoped
  include GatewayReadSlots

  COORDINATE_LIMIT = 100_000

  rate_limit to: 30, within: 1.minute, name: "empire-route-preview",
             by: -> { @country.id }, with: -> { head :too_many_requests }

  rescue_from EmpireGateway::Error, with: :no_route

  # POST /games/:game_name/route_preview
  def create
    coordinates = %i[from_x from_y to_x to_y].map { |name| integer_param(name) }
    return head :bad_request if coordinates.any?(&:nil?)

    from_x, from_y, to_x, to_y = coordinates
    batch = EmpireGateway.run_command(
      game: @game.name, session_id: @session.id,
      line: "bestpath #{from_x},#{from_y} #{to_x},#{to_y}", timeout: 5
    )
    render json: { path: EmpireCommands::BestpathOutput.path(batch_text(batch)) }
  end

  private

  def integer_param(name)
    value = Integer(params[name].to_s, 10, exception: false)
    value if value && value.abs <= COORDINATE_LIMIT
  end

  def batch_text(batch)
    return "" if batch["discarded"]

    (batch["lines"] || []).map { |line| (line["runs"] || []).map { |run| run["text"] }.join }.join("\n")
  end

  def no_route(error)
    Rails.logger.warn("[route-preview] #{error.class}: #{error.message}")
    render json: { path: nil }
  end
end
