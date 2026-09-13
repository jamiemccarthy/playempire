# Refreshes the turn number and next update time on every running game, by
# reading from each game's deity session. Scheduled periodically so the games
# list stays current without a round trip to Empire at page render.
class GameStatusRefreshJob < ApplicationJob
  queue_as :default

  retry_on EmpireGateway::Unavailable, wait: 30.seconds, attempts: 3

  def perform
    Game.where(status: "running").where.not(set_up_at: nil).find_each do |game|
      GameStatusRefresher.new(game).call
    rescue => e
      Rails.logger.error("[game-status-refresh] #{game.name}: #{e.class}: #{e.message}")
      Sentry.capture_exception(e) if defined?(Sentry)
    end
  end
end
