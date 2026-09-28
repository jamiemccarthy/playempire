# The list a signed-in player lands on: every game that is ready or finished,
# and what they can do with each one.
class GamesController < ApplicationController
  # A finished game's page is public so its history and standings can be read
  # without an account; a pending or running game still needs sign-in.
  allow_unauthenticated_access only: :show

  def index
    @pending_games = Game.where(status: "pending").where.not(set_up_at: nil).order(:name)
    @running_games = Game.where(status: "running").where.not(set_up_at: nil).order(:name)
    @finished_games = Game.where(status: "finished").order(finished_at: :desc)

    games = @pending_games + @running_games + @finished_games
    game_ids = games.map(&:id)

    @countries_by_game = Country.where(game_id: game_ids).order(:number).group_by(&:game_id)
    @my_countries = current_user.countries.where(game_id: game_ids).index_by(&:game_id)
    @unclaimed = Country.unclaimed.where(game_id: game_ids).group(:game_id).count
    @reservations = current_user.game_reservations.active.where(game_id: game_ids).index_by(&:game_id)
  end

  def show
    @game = Game.find_by!(name: params[:game_name])

    # A finished game is public; anything else redirects a signed-out visitor
    # to sign in (matching the games list).
    return request_authentication unless @game.finished? || authenticated?

    @countries = @game.countries.order(:number)
    @my_country = @game.country_for(current_user)
    @reservation = @game.reservation_for(current_user)

    if @game.finished?
      @final_turn = WorldSnapshot.last_turn(@game)
      @final_state = WorldSnapshot.reconstruct(game: @game, turn: @final_turn) if @final_turn
    end
  end
end
