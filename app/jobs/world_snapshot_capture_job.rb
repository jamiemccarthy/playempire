# Captures a world snapshot for each running game after its update has fired.
#
# Runs every minute. For each running game with a known turn number, it
# captures the world unless a snapshot already exists for that turn. The turn
# comes from GameStatusRefreshJob, which reads it within a minute of a
# scheduled update. No wait after the update is needed: Empire runs an update
# holding a lock every command needs, so a deity read never sees a
# half-finished one.
#
# The job is idempotent per turn — the unique index on (game_id, turn) in
# world_snapshots prevents duplicates — so running it more than once between
# updates is harmless.
#
# The deity session is shared with GameStatusRefreshJob (the registry returns
# the existing session for the same game+country). The gateway serializes
# commands within a session, so the two jobs cannot collide; one waits for
# the other's current command to finish.
class WorldSnapshotCaptureJob < ApplicationJob
  queue_as :default

  retry_on EmpireGateway::Unavailable, wait: 30.seconds, attempts: 3

  def perform
    Game.where(status: "running").where.not(turn: nil).find_each do |game|
      capture_game(game)
    end
  end

  private

  def capture_game(game)
    return if WorldSnapshot.exists?(game: game, turn: game.turn)

    WorldSnapshotCapture.new(game).call
  rescue => e
    Rails.logger.error("[world-snapshot] #{game.name}: #{e.class}: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
  end
end
