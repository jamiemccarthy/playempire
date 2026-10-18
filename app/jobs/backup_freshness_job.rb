require "time"

# Alerts when a game's pre-update archives stop being written.
#
# The pre_update_hook runs before every update and prints "empire-backup ok
# <stamp>" to stdout (or "empire-backup failed" to stderr on failure). This
# job reads container logs back to the game's last due update and checks
# that a backup message appeared after it. If not — whether because the hook
# failed, the hook is misconfigured and not running, or the container is
# down — it logs a warning that BetterStack picks up and captures to Sentry.
#
# Update intervals vary by game type: a blitz updates every 10 minutes, a
# long-term game daily or every few days. The lookback is therefore per-game,
# not a fixed window.
#
# Reads the container's log since the update was due, through the
# game-containers service (ContainerManager#logs).
class BackupFreshnessJob < ApplicationJob
  queue_as :default

  # Extra margin after the scheduled update time before we declare the
  # backup stale. The hook runs during the update, which is not instant.
  GRACE_PERIOD = 5.minutes

  def perform
    manager = ContainerManager.new
    unless manager.available?
      warn_and_report("[backup-freshness] The game-containers service or Docker is unreachable; no game's backups can be checked")
      return
    end

    Game.where(status: "running").find_each do |game|
      unless game.container_name
        alert(game, "no container to read logs from")
        next
      end

      check_game(manager, game)
    end
  end

  private

  def check_game(manager, game)
    due_at = latest_due(game)
    return unless due_at

    # Look back to just before the update was due, so we catch the backup
    # message for that update even if it ran a little early.
    since = (due_at - 1.minute).strftime("%Y-%m-%dT%H:%M:%S")
    logs = manager.logs(container_name: game.container_name, since: since)
    backup_lines = logs.lines.select { |l| l.include?("empire-backup") }

    if backup_lines.empty?
      alert(game, "no backup message since update due at #{due_at}")
      return
    end

    failures = backup_lines.select { |l| l.include?("failed") }
    return if failures.empty?

    alert(game, "backup failure in container logs: #{failures.map(&:strip).join('; ')}")
  end

  # The latest update, run or overdue, that is at least GRACE_PERIOD old: the
  # last one that ran (last_update_at), or a scheduled one that never happened
  # (next_update_at in the past, because the status refresh moves it forward
  # once an update runs). Either way its backup line should be in the log.
  def latest_due(game)
    [ game.last_update_at, game.next_update_at ].compact.select { |time| time <= GRACE_PERIOD.ago }.max
  end

  def alert(game, message)
    Rails.logger.warn("[backup-freshness] #{game.name}: #{message}")
    Sentry.capture_message("Backup stale for #{game.name}: #{message}") if defined?(Sentry)
  end

  def warn_and_report(message)
    Rails.logger.warn(message)
    Sentry.capture_message(message) if defined?(Sentry)
  end
end
