# The headlines part of the "while you were away" summary (R-102): the news
# items naming this country since the player was last seen, read from the
# player's own `xdump news`. It costs no BTUs, and the play page loads it once,
# after the other panes, because the gateway runs one command at a time per
# session.
class AwayHeadlinesController < ApplicationController
  include EmpireSessionScoped
  include GatewayReadSlots

  rate_limit to: 6, within: 1.minute, name: "empire-away-headlines",
             by: -> { @country.id }, with: -> { head :no_content }

  # A gateway refusal, sanctuary, or a question waiting for an answer all mean
  # the headlines cannot be read now, which is nothing to tell a returning
  # player: the frame comes back empty, as it does with no headlines.
  rescue_from EmpireGateway::Error, with: :headlines_unavailable
  rescue_from EmpireGateway::SanctuaryBlocked, with: :headlines_in_sanctuary

  def show
    since = Time.zone.at(params[:since].to_i)
    items = EmpireGateway.news(game: @game.name, session_id: @session.id)
    @headlines = NewsHeadlines.naming(country: @country, items: items, since: since)
  end

  private

  # Empire refuses `xdump news` to a country still in sanctuary.
  def headlines_in_sanctuary
    @headlines = []
    render :show
  end

  def headlines_unavailable(error)
    Rails.logger.warn("[away-headlines] #{error.class}: #{error.message}")
    @headlines = []
    render :show
  end
end
