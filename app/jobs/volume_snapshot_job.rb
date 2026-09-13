# Creates daily snapshots of each running game's data volume, stored
# alongside the per-update archives but with a `snapshot-` prefix and
# longer retention (7 days vs the hook's 2 days).
#
# Scheduled daily. Avoids update windows by checking the game's
# `next_update_at` — if an update is due within 2 minutes, the snapshot
# is skipped (the job will run again the next day). The pre_update_hook
# already archives every update; this is for a coarser, longer-retention
# copy.
class VolumeSnapshotJob < ApplicationJob
  queue_as :default

  def perform
    manager = ContainerManager.new
    return unless manager.available?

    Game.where(status: "running").where.not(container_name: nil).find_each do |game|
      snapshot_game(manager, game)
    end
  end

  private

  def snapshot_game(manager, game)
    if update_imminent?(game)
      Rails.logger.info("[volume-snapshot] #{game.name}: update due, skipping")
      return
    end

    if manager.snapshot(container_name: game.container_name)
      Rails.logger.info("[volume-snapshot] #{game.name}: snapshot created")
    else
      Rails.logger.warn("[volume-snapshot] #{game.name}: snapshot failed")
      Sentry.capture_message("Volume snapshot failed for #{game.name}") if defined?(Sentry)
    end
  end

  def update_imminent?(game)
    return false unless game.next_update_at

    game.next_update_at < 2.minutes.from_now
  end
end
