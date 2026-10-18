# Uploads each running game's newest backup archive to R2, so archives
# survive a VM disk failure. Scheduled every 10 minutes — the pre_update_hook
# writes archives before every update, and this job copies the newest one
# to R2 if it has not been copied yet.
#
# Reads archives through the game-containers service, which reads them with a
# short-lived container, and uploads via the aws-sdk-s3 gem to the same R2
# bucket Active Storage uses, under a "backups/" prefix.
class BackupUploadJob < ApplicationJob
  queue_as :default

  def perform
    manager = ContainerManager.new
    unless manager.available?
      Rails.logger.warn("[r2-backup] The game-containers service or Docker is unreachable; no archives copied")
      return
    end

    Game.where(status: "running").find_each do |game|
      unless game.container_name
        Rails.logger.warn("[r2-backup] #{game.name}: no container to read archives from")
        next
      end

      R2BackupUploader.new(game, manager: manager).call
    end
  end
end
