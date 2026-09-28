# The replay timeline for a finished game: a scrub bar over the game's turns,
# showing the world at that turn and the commands that ran during it.
#
# Gated by the same GameHistoryAccess rule as snapshots — public once the game
# is finished, admin-only while it runs, 404 otherwise. The map frame re-renders
# with a `?turn=` navigation, which is one request per scrub stop, never one per
# frame of an animation.
class TimelinesController < ApplicationController
  include GameHistoryAccess

  allow_unauthenticated_access

  def show
    @game = Game.find_by!(name: params[:game_name])
    require_history_access!

    latest_turn = WorldSnapshot.last_turn(@game)
    if latest_turn.nil?
      @no_history = true
      return
    end

    @snapshots = WorldSnapshot.where(game: @game).order(:turn)
    @turn = choose_turn(latest_turn)
    @chapter = WorldReader.at_turn(game: @game, turn: @turn)
  end

  private

  # Defaults to the most recent turn; clamps an out-of-range request to it.
  def choose_turn(latest_turn)
    requested = params[:turn].to_i
    requested >= 1 && requested <= latest_turn ? requested : latest_turn
  end
end
