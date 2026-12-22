# Runs the game reconciler periodically to detect drift between the database
# and the containers Docker is actually running.
#
# Drift is logged and sent to Sentry; an admin decides whether to fix it,
# because stopping or destroying a container is a human act when a game is
# running. The same listing keeps the history of crashes Docker restarted
# (ContainerRestart, D-73) and which image each game runs (D-88), and
# copies the config files of a game with none stored (D-89).
class GameReconciliationJob < ApplicationJob
  queue_as :default

  def perform
    manager = ContainerManager.new
    return unless manager.available?

    containers = manager.list
    ContainerRestart.record(containers)
    Game.record_server_images(containers)
    GameConfig.copy_missing(containers, manager: manager)
    drift = GameReconciler.new(container_lister: AdminAnomalies::CachedListing.new(list: containers)).call

    return unless drift.any?

    drift.each do |entry|
      Rails.logger.warn("[game-reconciler] #{entry.detail}")
    end
    Sentry.capture_message("Game container drift detected",
                           level: :warning,
                           extra: { drift: drift.map(&:to_h) }) if defined?(Sentry)
  end
end
