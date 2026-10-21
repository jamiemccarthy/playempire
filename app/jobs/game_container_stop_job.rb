# Stops a finished game's container (D-30). Game#finish! queues it, so the
# game is finished whether or not Docker answers, and a refusal is retried. The
# volumes stay, and an admin can start the container again to look at the
# world; the game stays finished.
class GameContainerStopJob < ApplicationJob
  queue_as :default
  retry_on ContainerManager::Error, wait: :polynomially_longer, attempts: 5

  def perform(game)
    return unless game.finished? && game.container_name

    ContainerManager.new.stop(container_id: game.container_name)
  rescue ContainerManager::NotFound
    # Already gone; nothing to stop.
  end
end
