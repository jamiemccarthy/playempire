# Removes a destroyed game's container and its named volumes. The admin
# destroy action enqueues it once the row is gone, so a Docker failure can't
# leave a row behind, and a failure here is retried rather than lost.
class GameContainerRemovalJob < ApplicationJob
  queue_as :default
  retry_on ContainerManager::Error, wait: :polynomially_longer, attempts: 5

  def perform(container_name)
    manager = ContainerManager.new
    begin
      manager.destroy(container_id: container_name)
    rescue ContainerManager::NotFound
      # Already gone; its volumes may not be.
    end
    manager.remove_volumes(container_name)
  end
end
