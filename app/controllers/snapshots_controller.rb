# Serves world snapshots for a game. During a running game, only admins can
# see snapshots — a player must not be able to read what their opponents are
# doing. After the game is finished (Phase Z), snapshots are public so anyone
# can scrub through the game's history.
#
# Non-admins get 404, not 403, matching the anti-enumeration principle used
# throughout the auth system: a signed-in non-admin cannot tell the snapshots
# route exists for a running game.
class SnapshotsController < ApplicationController
  allow_unauthenticated_access

  def index
    @game = Game.find_by!(name: params[:game_name])
    require_access!
    @snapshots = WorldSnapshot.where(game: @game).order(:turn)
  end

  def show
    @game = Game.find_by!(name: params[:game_name])
    require_access!
    @turn = params[:turn].to_i
    @state = WorldSnapshot.reconstruct(game: @game, turn: @turn)
  end

  private

  def require_access!
    return if @game.finished? || current_user&.admin?

    raise ActionController::RoutingError, "Not Found"
  end
end
