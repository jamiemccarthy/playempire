# Taking one of a game's unclaimed countries.
#
# Which country a player gets is not theirs to pick. `fairland` grows the
# continents so that every starting position is worth the same, and choosing
# among them would undo that as well as inviting a race for whichever one
# looked best. So the lowest-numbered unclaimed country is assigned, and the
# only decision here is the name.
class ClaimsController < ApplicationController
  before_action :set_game
  before_action :send_players_with_a_country_to_it

  def new
    @remaining = @game.countries.unclaimed.count
  end

  def create
    @name = params.expect(country: [ :name ]).fetch(:name).to_s.strip
    country = CountryClaim.new(game: @game, user: current_user, name: @name).call

    redirect_to game_play_path(@game),
                notice: "#{country.name} is yours. Your capital is at #{country.capital_x},#{country.capital_y}."
  rescue CountryClaim::Error, EmpireGateway::Error => e
    Rails.logger.warn("[claim] #{@game.name} for user #{current_user.id}: #{e.class}: #{e.message}")
    flash.now[:alert] = e.message
    @remaining = @game.countries.unclaimed.count
    render :new, status: :unprocessable_content
  end

  private

  def set_game
    @game = Game.find_by!(name: params[:game_name])
  end

  def send_players_with_a_country_to_it
    country = @game.country_for(current_user)
    redirect_to game_play_path(@game) if country
  end
end
