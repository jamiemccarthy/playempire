# The player who created a game ends it (D-85). Admins end games from the
# admin page (Admin::GamesController#finish).
class GameEndingsController < ApplicationController
  DEFAULT_REASON = "Ended by the player who created it.".freeze

  def create
    # Anyone but the creator, an admin included, gets a 404.
    game = Game.where(created_by: current_user).find_by!(name: params[:game_name])
    reason = params.expect(ending: [ :reason ]).fetch(:reason).to_s.strip.presence || DEFAULT_REASON

    GameEnder.new(game).declare(reason: reason.truncate(200), by: current_user)
    redirect_to game_path(game), notice: "#{game.name} is finished.", status: :see_other
  rescue ArgumentError => e
    redirect_to game_path(game), alert: e.message, status: :see_other
  end
end
