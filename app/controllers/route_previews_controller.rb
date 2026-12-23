# The route preview for a clicked destination (R-75, D-46): asks Empire's own
# `bestpath <from> <to>` on the player's session and returns the direction
# letters, which the command line then holds for the player to read, edit and
# send (D-57). `bestpath` costs no BTUs (D-58).
#
# The response is JSON: `{ "path": "jjnh" }`, or `{ "path": null }` when Empire
# offers no route (not owned, no owned path, a question open, no reply in time).
# The browser then inserts the bare coordinate instead.
#
# With `explore`, the destination need not be owned: one `bestpath` to it and
# its six neighbors (`@x,y:1`) gives the route through owned land and the last
# step into it (BestpathOutput.explore_path). `"unreachable": true` then says
# Empire answered and none of those sectors has an owned path from the start,
# so a coordinate would fail too.
class RoutePreviewsController < ApplicationController
  include EmpireSessionScoped
  include GatewayReadSlots

  COORDINATE_LIMIT = 100_000

  rate_limit to: 30, within: 1.minute, name: "empire-route-preview",
             by: -> { @country.id }, with: -> { head :too_many_requests }

  rescue_from EmpireGateway::Error, with: :no_route

  # The preview is a command run because the player asked for a route, so it
  # stops while the game is closed (D-91).
  before_action -> { render json: { path: nil } unless @game.open_for_play? }

  # POST /games/:game_name/route_preview
  def create
    coordinates = %i[from_x from_y to_x to_y].map { |name| integer_param(name) }
    return head :bad_request if coordinates.any?(&:nil?)

    from_x, from_y, to_x, to_y = coordinates
    explore = params[:explore] == true || params[:explore] == "true"
    destination = explore ? "@#{to_x},#{to_y}:1" : "#{to_x},#{to_y}"
    batch = EmpireGateway.run_command(
      game: @game.name, session_id: @session.id,
      line: "bestpath #{from_x},#{from_y} #{destination}", timeout: 5
    )
    return render(json: { path: EmpireCommands::BestpathOutput.path(batch_text(batch)) }) unless explore

    path = EmpireCommands::BestpathOutput.explore_path(batch_text(batch), to_x: to_x, to_y: to_y,
                                                       world_x: @game.world_x, world_y: @game.world_y)
    render json: { path: path, unreachable: path.nil? && batch["discarded"].nil? }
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
