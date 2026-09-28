# Captures a world snapshot for each running game after its update has fired.
#
# Runs every minute. For each running game with a known turn number, it checks
# whether a snapshot already exists for that turn (skip if so) and whether the
# update has had time to complete (skip if the update is still in progress).
# The grace period matches BackupFreshnessJob's: the pre_update_hook writes
# the archive during the update, which is not instant.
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

  GRACE_PERIOD = 2.minutes

  def perform
    Game.where(status: "running").where.not(turn: nil).find_each do |game|
      capture_game(game)
    end
  end

  private

  def capture_game(game)
    due_at = game.next_update_at
    return unless due_at
    return if due_at > GRACE_PERIOD.ago

    return if WorldSnapshot.exists?(game: game, turn: game.turn)

    WorldSnapshotCapture.new(game).call
  rescue => e
    Rails.logger.error("[world-snapshot] #{game.name}: #{e.class}: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
  end
end
