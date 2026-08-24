# The structured sector map: PLAN.md §2.5.1's three tiers (owned, in sight
# now, remembered), composited by the gateway's Empire::SectorMapView and
# rendered as a grid rather than left as `map`/`bmap` prose in the transcript.
class MapsController < ApplicationController
  include EmpireSessionScoped

  # `map` and `bmap` mutate the player's own file on the server (`PLAN.md` §8
  # pitfall 4), so this is a deliberate poll, never something to put behind
  # Turbo on a timer. The limit exists so a reload loop cannot hammer it.
  rate_limit to: 12, within: 1.minute, name: "empire-map",
             by: -> { @country.id }, with: -> { redirect_to game_play_path(@game), alert: too_fast_message }

  # rescue_from checks its handlers in reverse declaration order, so the more
  # specific SanctuaryBlocked handler has to come after the general one to
  # win over it for that subclass.
  rescue_from EmpireGateway::Error, with: :report_gateway_trouble
  rescue_from EmpireGateway::SanctuaryBlocked, with: :report_sanctuary_blocked

  def show
    @cells = EmpireGateway.sector_map(game: @game.name, session_id: @session.id)
  end

  private

  def too_fast_message = "The map was just refreshed. Try again in a moment."

  def report_sanctuary_blocked
    redirect_to game_play_path(@game),
      alert: "Run \"break\" first — the map isn't available until your country leaves sanctuary."
  end

  def report_gateway_trouble(error)
    Rails.logger.warn("[map] #{error.class}: #{error.message}")
    redirect_to game_play_path(@game), alert: error.message
  end
end
