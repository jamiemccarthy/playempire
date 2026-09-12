# Runs the game reconciler periodically to detect drift between the database
# and the containers Docker is actually running.
#
# Drift is logged and sent to Sentry; an admin decides whether to fix it,
# because stopping or destroying a container is a human act when a game is
# running.
class GameReconciliationJob < ApplicationJob
  queue_as :default

  def perform
    return unless docker_available?

    drift = GameReconciler.new(container_lister: ContainerManager.new).call

    return unless drift.any?

    drift.each do |entry|
      Rails.logger.warn("[game-reconciler] #{entry.detail}")
    end
    Sentry.capture_message("Game container drift detected",
                           level: :warning,
                           extra: { drift: drift.map(&:to_h) }) if defined?(Sentry)
  end

  private

  def docker_available?
    _, status = Open3.capture2e("docker", "info")
    status.success?
  rescue Errno::ENOENT
    false
  end
end
