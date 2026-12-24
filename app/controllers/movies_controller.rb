# A game's history as data the replay plays in the browser (WorldMovie). Under
# the same GameHistoryAccess rule as the timeline (D-36): public once the game
# is finished, admin-only while it runs, 404 otherwise.
class MoviesController < ApplicationController
  include GameHistoryAccess

  allow_unauthenticated_access

  def show
    @game = Game.find_by!(name: params[:game_name])
    require_history_access!

    if stale?(etag: [ WorldMovie::VERSION, @game.id, @game.status, WorldSnapshot.last_turn(@game) ])
      render json: WorldMovie.json(@game)
    end
  end
end
