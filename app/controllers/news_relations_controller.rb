# The news and relations pane (R-101): the newest headlines from the player's
# own `xdump news`, and the relations the player's own `xdump relat` shows,
# which Empire masks for this country. Both reads cost no BTUs and run on the
# player's own session. The play page loads the pane after the others, because
# the gateway runs one command at a time per session.
class NewsRelationsController < ApplicationController
  include EmpireSessionScoped
  include GatewayReadSlots

  HEADLINE_LIMIT = 8

  rate_limit to: 12, within: 1.minute, name: "empire-news-relations",
             by: -> { @country.id }, with: -> { head :no_content }

  # Neither read was tried: the session couldn't be opened, or no read slot was
  # free. A refresh answers 204, which leaves the pane showing what it had; a
  # full page says both halves couldn't be read.
  rescue_from EmpireGateway::Error, with: :pane_unavailable

  def show
    @headlines = read(:news) do
      items = EmpireGateway.news(game: @game.name, session_id: @session.id)
      NewsHeadlines.recent(game: @game, items: items, limit: HEADLINE_LIMIT).reverse
    end
    @relations = read(:relations) do
      records = EmpireGateway.own_relations(game: @game.name, session_id: @session.id)
      RelationsSummary.for(country: @country, records: records)
    end
  end

  private

  def pane_unavailable(error)
    Rails.logger.warn("[news-relations] #{error.class}: #{error.message}")
    return head :no_content if turbo_frame_request?

    @headlines = @relations = nil
    render :show
  end

  # Runs one read. Empire refuses both tables to a country in sanctuary, so
  # that is reported as :sanctuary; any other gateway refusal, or a question
  # waiting for an answer, as nil. One failing read does not blank the other.
  def read(name)
    yield
  rescue EmpireGateway::SanctuaryBlocked
    :sanctuary
  rescue EmpireGateway::Error => error
    Rails.logger.warn("[news-relations] #{name}: #{error.class}: #{error.message}")
    nil
  end
end
