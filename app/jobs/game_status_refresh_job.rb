# Refreshes the turn number and next update time on running games, by reading
# from each game's deity session, so pages can show them without a round trip
# to Empire at render.
#
# Each read is a login that the game's server logs, so the every-minute run
# reads only games that can have something new: the stored next update has
# come, or the turn or next update isn't known. A game whose update is late is
# read each minute until it runs. The hourly run passes `all: true`, which
# catches an update forced, or a schedule changed, outside this app.
class GameStatusRefreshJob < ApplicationJob
  queue_as :default

  retry_on EmpireGateway::Unavailable, wait: 30.seconds, attempts: 3

  def perform(all: false)
    games = Game.where(status: "running").where.not(set_up_at: nil)
    games = games.where("turn IS NULL OR next_update_at IS NULL OR next_update_at <= ?", Time.current) unless all

    games.find_each do |game|
      GameStatusRefresher.new(game).call
    rescue => e
      Rails.logger.error("[game-status-refresh] #{game.name}: #{e.class}: #{e.message}")
      Sentry.capture_exception(e) if defined?(Sentry)
    end
  end
end
