# The play page's heartbeat: while a page is open it posts here, and the
# country's `last_seen_turn` follows the game's current turn. That is what
# stops a player watching the page through an update from being told, on their
# next visit, that they missed it (R-102). No Empire session is needed.
class SeenController < ApplicationController
  before_action :set_game_and_country

  def create
    @country.mark_seen!(turn: @game.turn)
    head :no_content
  end

  private

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    redirect_without_country(@game) unless @country
  end
end
