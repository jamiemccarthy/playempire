# Sets a game up once its Empire container is answering.
#
# Setting up is dozens of round trips to a container that has just booted, so
# it never runs in a request. A failure here leaves the game `pending` with
# whatever setup managed to do already recorded, and running the job again
# picks up from there.
class GameSetupJob < ApplicationJob
  queue_as :default

  # The container is either up or it is not; retrying inside the job would just
  # hold a worker while it waits.
  retry_on EmpireGateway::Unavailable, wait: 30.seconds, attempts: 5

  def perform(game)
    # Ended by its creator before setup began (D-85).
    return GameContainerStopJob.perform_later(game) if game.finished?

    GameSetup.new(game).call
  rescue GameSetup::Error => e
    Rails.logger.error("[game-setup] #{game.name} failed: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
    raise
  end
end
