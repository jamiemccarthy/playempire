# What the play page's transcript missed while its websocket was down.
#
# Action Cable doesn't resend messages, so once the page is connected again it
# asks here for everything saved after the position it has reached
# (transcript_controller.js). The saved text is what a reload would show. The
# panes a broadcast updates come with it, since one of those may have been
# missed too.
#
# Answers as JSON rather than Turbo Streams because the page has to compare the
# answer with output that arrived while it was on its way.
class TranscriptsController < ApplicationController
  before_action :set_game_and_country

  def show
    # The text is read before the prompt, so the prompt is never older than
    # the last line sent with it.
    from, position, text = missed_text
    render json: { from: from, to: position, lines: helpers.empire_scrollback(text).presence,
                   prompt: prompt, panes: panes }
  end

  private

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    redirect_without_country(@game) unless @country
  end

  def missed_text
    scrollback = @country.scrollback
    return [ 0, 0, "" ] unless scrollback

    # A position past the end is from another game of the same name, so
    # everything saved is new to the page.
    after = params[:after].to_i
    after = 0 unless after.between?(0, scrollback.position)
    [ after, scrollback.position, scrollback.text_after(after) ]
  end

  # What the server is waiting for, as the page shows it: the prompt block, the
  # BTU count, and the open question that ends the transcript. Nil when that
  # isn't known, and the page keeps what it has: no session is open (one isn't
  # opened for this, which would log an idle page's country in to Empire), a
  # command is running, or the gateway doesn't answer.
  def prompt
    session = open_session
    return if session.nil? || session.busy?

    question = session.question.presence if session.awaiting_argument?
    {
      type: session.prompt[:type],
      text: session.prompt[:text].to_s,
      html: partial("empire/outputs/prompt", prompt: session.prompt),
      btus: (partial("empire/outputs/btus", btus: session.btus) if session.btus),
      open_question: (partial("empire/outputs/open_question", question: question) if question)
    }
  end

  # Everything else on the page that only a broadcast updates, by element id, as
  # a reload would show it. All of it renders from stored rows: no Empire
  # command is run (D-28, D-58).
  def panes
    {
      EmpireOutputBroadcast::CLOCK => partial("plays/clock", game: @game),
      EmpireOutputBroadcast::WARNINGS => partial("plays/warnings", country: @country),
      EmpireOutputBroadcast::BUDGET => partial("plays/budget", country: @country),
      EmpireOutputBroadcast::CHECKLIST => partial("plays/checklist", country: @country),
      EmpireOutputBroadcast::STANDING => partial("plays/command_help_standing", country: @country),
      MessageBroadcast::UNREAD_COUNT => partial("messages/unread_count", count: @country.received_deliveries.unread.count)
    }
  end

  def open_session
    payload = EmpireGateway.player_session(game: @game.name, country: @country.gateway_name)
    EmpireSession.from_gateway(payload) if payload
  rescue EmpireGateway::Error => error
    Rails.logger.warn("[transcript] #{error.class}: #{error.message}")
    nil
  end

  def partial(name, **locals) = render_to_string(partial: name, formats: [ :html ], locals: locals)
end
