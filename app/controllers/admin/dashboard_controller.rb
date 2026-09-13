module Admin
  class DashboardController < BaseController
    def index
      @running_games = Game.where(status: "running").order(:name)
      @pending_games = Game.where(status: "pending").order(:name)
      @finished_games = Game.where(status: "finished").order(finished_at: :desc)
    end
  end
end
