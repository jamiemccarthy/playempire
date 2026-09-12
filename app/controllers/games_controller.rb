# The list a signed-in player lands on: every game that is ready or finished,
# and what they can do with each one.
class GamesController < ApplicationController
  def index
    @pending_games = Game.where(status: "pending").where.not(set_up_at: nil).order(:name)
    @running_games = Game.where(status: "running").where.not(set_up_at: nil).order(:name)
    @finished_games = Game.where(status: "finished").order(finished_at: :desc)

    games = @pending_games + @running_games + @finished_games
    @countries = current_user.countries.where(game: games).index_by(&:game_id)
    @unclaimed = Country.unclaimed.where(game: games).group(:game_id).count
    @reservations = current_user.game_reservations.active.where(game: games).index_by(&:game_id)
  end
end
