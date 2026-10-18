module Admin
  class DashboardController < BaseController
    # [T] How far back the recent-players list looks.
    RECENT_PLAYERS_WINDOW = 7.days

    def index
      @anomalies = AdminAnomalies.all
      @recent_players = User.active_since(RECENT_PLAYERS_WINDOW.ago).preload(:email_address_record, countries: :game)
      @running_games = with_people(Game.where(status: "running").order(:name))
      @pending_games = with_people(Game.where(status: "pending").order(:name))
      @finished_games = with_people(Game.where(status: "finished").order(finished_at: :desc))
      @categories = ForumCategory.order(:name)
      @pending_moderation = Report.where(resolved_at: nil).count + SeriousMatch.where(resolved_at: nil).count
    end

    private

    # Each listed game shows who plays it and who is signed up (_game_people).
    def with_people(games)
      games.preload(countries: { user: :email_address_record }, game_reservations: { user: :email_address_record })
    end
  end
end
