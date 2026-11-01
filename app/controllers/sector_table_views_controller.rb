# Records that the signed-in player scrolled the map pane down to the sector
# table, which ticks that step of the first-session checklist (R-104). The time
# is stored on the country and set once. No Empire session is needed.
class SectorTableViewsController < ApplicationController
  before_action :set_game_and_country

  def create
    unless @country.sector_table_viewed_at
      @country.update_columns(sector_table_viewed_at: Time.current)
      EmpireOutputBroadcast.checklist(game: @game.name, country: @country.gateway_name)
    end
    head :no_content
  end

  private

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    redirect_without_country(@game) unless @country
  end
end
