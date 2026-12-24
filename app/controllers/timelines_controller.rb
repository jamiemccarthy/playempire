# The replay of a finished game: its map, which plays through every turn in the
# browser (WorldMovie), and the commands given during the turn it rests on.
#
# Gated by the same GameHistoryAccess rule as snapshots — public once the game
# is finished, admin-only while it runs, 404 otherwise. When the replay comes
# to rest on another turn, the page asks for that turn's commands alone, in a
# Turbo Frame; the map needs no request.
class TimelinesController < ApplicationController
  include GameHistoryAccess

  allow_unauthenticated_access

  def show
    @game = Game.find_by!(name: params[:game_name])
    require_history_access!

    turns = WorldSnapshot.where(game: @game).order(:turn).pluck(:turn)
    return if turns.empty?

    @turns = [ turns.first, turns.last ]
    @chapter = WorldReader.at_turn(game: @game, turn: choose_turn(turns))
    render partial: "timelines/commands", locals: { chapter: @chapter } if turbo_frame_request_id == "timeline-commands"
  end

  private

  # The last captured turn at or before the one asked for. Without a turn, or
  # with one before the first, the latest.
  def choose_turn(turns)
    turns.reverse.find { |turn| turn <= params[:turn].to_i } || turns.last
  end
end
