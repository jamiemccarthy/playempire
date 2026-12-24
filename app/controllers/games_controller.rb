# The list a signed-in player lands on: every game that is ready or finished,
# and what they can do with each one.
class GamesController < ApplicationController
  # A finished game's page is public so its history and standings can be read
  # without an account; a pending or running game still needs sign-in.
  allow_unauthenticated_access only: :show

  include GameOptionsParams

  # A player creates a game, within their own cap and the site's (D-85).
  def new
    load_slots
  end

  def create
    options = game_options_from_params
    PlayerGameCreation.new(user: current_user, options: options).call
    redirect_to game_path(options.name),
                notice: "Your game is being set up. It will appear in the games list when it's ready."
  rescue GameOptions::Invalid, PlayerGameCreation::Refused, GameOrchestrator::Error => e
    flash.now[:alert] = e.message
    @game_params = params[:game]
    load_slots
    render :new, status: :unprocessable_content
  end

  def index
    @pending_games = Game.where(status: "pending").where.not(set_up_at: nil).order(:name)
    @running_games = Game.where(status: "running").where.not(set_up_at: nil).order(:name)
    @finished_games = Game.where(status: "finished").order(finished_at: :desc)

    games = @pending_games + @running_games + @finished_games
    game_ids = games.map(&:id)

    @countries_by_game = Country.where(game_id: game_ids).order(:number).group_by(&:game_id)
    @my_countries = current_user.countries.where(game_id: game_ids).index_by(&:game_id)
    @reservations = current_user.game_reservations.active.where(game_id: game_ids).index_by(&:game_id)
  end

  def show
    @game = Game.find_by!(name: params[:game_name])

    # A finished game is public; anything else redirects a signed-out visitor
    # to sign in (matching the games list).
    return request_authentication unless @game.finished? || authenticated?

    @countries = @game.countries.order(:number)
    @created_by_me = authenticated? && @game.created_by_id == current_user.id
    @my_country = @game.country_for(current_user)
    @reservation = @game.reservation_for(current_user)

    if @game.finished?
      @turns = WorldSnapshot.where(game: @game).pick(Arel.sql("MIN(turn)"), Arel.sql("MAX(turn)"))
      @final_state = WorldSnapshot.reconstruct(game: @game, turn: @turns.last) if @turns.last
    end
  end

  private

  def load_slots
    @slots_used = Game.pending_or_running.where(created_by: current_user).count
    @slots_allowed = current_user.max_pending_or_running_games
    @site_full = Game.pending_or_running.count >= Game::MAX_PENDING_OR_RUNNING_GAMES
  end
end
