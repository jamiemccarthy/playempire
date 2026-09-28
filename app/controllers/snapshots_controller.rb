# Serves world snapshots for a game. During a running game, only admins can
# see snapshots — a player must not be able to read what their opponents are
# doing. After the game is finished (Phase Z), snapshots are public so anyone
# can scrub through the game's history.
#
# The access rule is the shared GameHistoryAccess concern, the same one the
# command-journal timeline (Phase AC) will use.
class SnapshotsController < ApplicationController
  include GameHistoryAccess

  allow_unauthenticated_access

  def index
    @game = Game.find_by!(name: params[:game_name])
    require_history_access!
    @snapshots = WorldSnapshot.where(game: @game).order(:turn)
  end

  def show
    @game = Game.find_by!(name: params[:game_name])
    require_history_access!
    @turn = params[:turn].to_i
    @state = WorldSnapshot.reconstruct(game: @game, turn: @turn)
  end
end
