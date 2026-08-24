# The structured nation status page: PLAN.md §7's "structured tables" —
# the country's own xdump country * summary plus its ship/plane/land/nuke
# roster, composited by the gateway's Empire::NationView and rendered as a
# dashboard rather than left as `census`/`nation` prose in the transcript.
class NationsController < ApplicationController
  include EmpireSessionScoped

  rate_limit to: 12, within: 1.minute, name: "empire-nation",
             by: -> { @country.id }, with: -> { redirect_to game_play_path(@game), alert: too_fast_message }

  # rescue_from checks its handlers in reverse declaration order, so the more
  # specific SanctuaryBlocked handler has to come after the general one to
  # win over it for that subclass.
  rescue_from EmpireGateway::Error, with: :report_gateway_trouble
  rescue_from EmpireGateway::SanctuaryBlocked, with: :report_sanctuary_blocked

  def show
    @nation = EmpireGateway.nation(game: @game.name, session_id: @session.id)
  end

  private

  def too_fast_message = "The nation status was just refreshed. Try again in a moment."

  def report_sanctuary_blocked
    redirect_to game_play_path(@game),
      alert: "Run \"break\" first — nation status isn't available until your country leaves sanctuary."
  end

  def report_gateway_trouble(error)
    Rails.logger.warn("[nation] #{error.class}: #{error.message}")
    redirect_to game_play_path(@game), alert: error.message
  end
end
