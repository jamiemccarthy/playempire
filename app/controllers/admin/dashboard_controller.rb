module Admin
  class DashboardController < BaseController
    # [T] How far back the recent-players list looks.
    RECENT_PLAYERS_WINDOW = 7.days

    def index
      @anomalies = AdminAnomalies.all
      @recent_players = User.active_since(RECENT_PLAYERS_WINDOW.ago).preload(:email_address_record, countries: :game)
      @running_games = Game.where(status: "running").order(:name)
      @pending_games = Game.where(status: "pending").order(:name)
      @finished_games = Game.where(status: "finished").order(finished_at: :desc)
      @categories = ForumCategory.order(:name)
      @pending_moderation = Report.where(resolved_at: nil).count + SeriousMatch.where(resolved_at: nil).count
    end
  end
end
