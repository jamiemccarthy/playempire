# The structured nation status page: the country's own xdump country * summary
# plus its ship/plane/land/nuke roster, composited by the gateway's
# Empire::NationView and rendered as a dashboard rather than left as
# `census`/`nation` prose in the transcript.
class NationsController < ApplicationController
  include EmpireSessionScoped
  include GatewayReadSlots

  rate_limit to: 12, within: 1.minute, name: "empire-nation",
             by: -> { @country.id }, with: -> { report_too_fast }

  # rescue_from checks its handlers in reverse declaration order, so the more
  # specific SanctuaryBlocked handler has to come after the general one to
  # win over it for that subclass.
  rescue_from EmpireGateway::Error, with: :report_gateway_trouble
  rescue_from EmpireGateway::SanctuaryBlocked, with: :report_sanctuary_blocked
  rescue_from EmpireGateway::AwaitingAnswer, with: :report_awaiting_answer

  def show
    @nation = EmpireGateway.nation(game: @game.name, session_id: @session.id)
  end

  private

  def report_too_fast
    hold_pane || redirect_to(game_play_path(@game),
      alert: "The nation status was just refreshed. Try again in a moment.")
  end

  # On the play page the pane says why it's empty, rather than holding its
  # "Loading…" placeholder until the player leaves sanctuary.
  def report_sanctuary_blocked
    return render(:sanctuary) if turbo_frame_request?

    redirect_to(game_play_path(@game),
                alert: "Run \"break\" first — nation status isn't available until your country leaves sanctuary.")
  end

  # Reading the nation needs a command prompt, and the player's own command is
  # mid-question. Their answer is the only thing that clears it, so there is
  # nothing to say that the transcript is not already saying.
  def report_awaiting_answer
    hold_pane || redirect_to(game_play_path(@game),
      alert: "Answer the question in the transcript first — nation status can't be read mid-command.")
  end

  def report_gateway_trouble(error)
    Rails.logger.warn("[nation] #{error.class}: #{error.message}")
    hold_pane || redirect_to(game_play_path(@game), alert: error.message)
  end

  # The play page's nation pane polls this route, and a redirect there would be
  # followed into the play page — whose own nation pane is the "Loading…"
  # placeholder, so a failed poll would wipe the status the player is looking
  # at. An empty 204 leaves the frame exactly as it is. Answers truthily when
  # it renders, so callers can fall through to a redirect for the full page.
  def hold_pane
    return false unless turbo_frame_request?

    head :no_content
    true
  end
end
