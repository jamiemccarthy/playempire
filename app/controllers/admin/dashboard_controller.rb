module Admin
  class DashboardController < BaseController
    def index
      @anomalies = AdminAnomalies.all
      @running_games = Game.where(status: "running").order(:name)
      @pending_games = Game.where(status: "pending").order(:name)
      @finished_games = Game.where(status: "finished").order(finished_at: :desc)
      @categories = ForumCategory.order(:name)
      @pending_moderation = Report.where(resolved_at: nil).count + SeriousMatch.where(resolved_at: nil).count
    end
  end
end
