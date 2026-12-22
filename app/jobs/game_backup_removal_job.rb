require "aws-sdk-s3"

# Deletes a destroyed game's backup archives from R2. The admin destroy action
# enqueues it once the row is gone (D-55), and a failure is retried.
class GameBackupRemovalJob < ApplicationJob
  # An upload that was under way when the game was destroyed finishes first, so
  # its archive is deleted with the rest.
  WAIT = 5.minutes

  queue_as :default
  retry_on Aws::Errors::ServiceError, Seahorse::Client::NetworkingError, R2BackupUploader::NotDeleted,
           wait: :polynomially_longer, attempts: 5

  def perform(game_id)
    R2BackupUploader.delete_all(game_id)
  end
end
