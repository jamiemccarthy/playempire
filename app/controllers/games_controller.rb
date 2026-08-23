# The list a signed-in player lands on: every game that is ready, and what
# they can do with each one.
class GamesController < ApplicationController
  def index
    @games = Game.where(status: "running").where.not(set_up_at: nil).order(:name)

    # One country per player per game — the unique index on (game_id, user_id)
    # is what makes keying on the game safe here.
    @countries = current_user.countries.where(game: @games).index_by(&:game_id)
    @unclaimed = Country.unclaimed.where(game: @games).group(:game_id).count
  end
end
