# Gives a newly created game its container (GameProvisioner), queued by
# GameOrchestrator when an admin creates the game.
#
# Waiting for the container to boot is done by running again rather than by
# sleeping, so no worker is held while fairland builds the world. A container
# that never becomes ready ends in a failed job, visible at /admin/jobs, and
# leaves the game pending and not set up with its container in place; the
# admin can look at it, or destroy the game.
class GameProvisionJob < ApplicationJob
  queue_as :default

  # [T] How often, and how many times, to check that the container is ready.
  READY_WAIT = 5.seconds
  READY_ATTEMPTS = 24

  retry_on GameProvisioner::NotReady, wait: READY_WAIT, attempts: READY_ATTEMPTS
  retry_on ContainerManager::Error, wait: 30.seconds, attempts: 3

  def perform(game, options)
    GameProvisioner.new(game, GameOptions.restore(**options)).call
  end
end
