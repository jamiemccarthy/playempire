# Converts a pending game's reservations into claimed countries and starts
# the game's update clock.
#
# Runs at the game's starts_at, scheduled by GameSetup when the game was
# set up. For each active reservation, it claims the lowest-numbered
# unclaimed country using CountryClaim — the same path a player takes when
# claiming directly in a running game. Reservations without a country name
# or whose name was taken between reservation and start are skipped; the
# reservation stays on the row as a record.
#
# The game's status moves from pending to running regardless of how many
# reservations converted. A game with no reservations still starts — the
# countries are there for anyone to claim the ordinary way.
class GameStartJob < ApplicationJob
  queue_as :default

  def perform(game)
    return unless game.pending? && game.starts_at&.past?

    convert_reservations(game)
    game.update!(status: "running")
    Rails.logger.info("[game-start] #{game.name} is now running")
  end

  private

  def convert_reservations(game)
    game.game_reservations.active.includes(:user).find_each do |reservation|
      begin
        CountryClaim.new(game: game, user: reservation.user, name: reservation.country_name).call
        Rails.logger.info("[game-start] #{game.name}: claimed #{reservation.country_name} for user #{reservation.user.id}")
      rescue CountryClaim::Error => e
        # A failed claim is not a reason to stop the game. The player is left
        # without a country, and countries are taken only by reserving before
        # the start (R-70), so the admin dashboard lists them as signed up
        # without a country, and this warning says why.
        Rails.logger.warn("[game-start] #{game.name}: could not claim #{reservation.country_name} for user #{reservation.user.id}: #{e.message}")
      end
    end
  end
end
