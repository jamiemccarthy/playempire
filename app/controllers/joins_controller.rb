# Joining a running game: a player with no country takes a free one at once,
# under a name they choose, until some country in the game has left sanctuary
# (D-64). Before the start, players reserve instead (ReservationsController).
# The claim renames the country on the server first (CountryClaim), so this
# waits on the game's deity session.
class JoinsController < ApplicationController
  rate_limit to: 5, within: 1.minute, name: "join",
             by: -> { current_user.id }, with: -> { redirect_to games_path, alert: "Too many tries. Wait a minute and try again." }

  def create
    game = Game.find_by!(name: params[:game_name])
    refusal = game.join_refusal
    return redirect_to(games_path, alert: refusal) if refusal

    name = params.expect(join: [ :country_name ]).fetch(:country_name)
    country = CountryClaim.new(game: game, user: current_user, name: name).call

    redirect_to game_play_path(game), notice: "You are #{country.name} in #{game.name}."
  rescue CountryClaim::Error, EmpireGateway::Error => e
    Rails.logger.warn("[join] #{params[:game_name]} user #{current_user.id}: #{e.class}: #{e.message}")
    redirect_to games_path, alert: e.message
  end
end
