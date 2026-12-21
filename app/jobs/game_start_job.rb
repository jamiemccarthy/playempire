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
#
# Once the game is running, each player who reserved a seat is mailed that it
# has started. The status changes first, so a retry of this job returns
# before mailing anyone twice.
class GameStartJob < ApplicationJob
  queue_as :default

  def perform(game)
    return unless game.pending? && game.starts_at&.past?

    convert_reservations(game)
    game.update!(status: "running")
    Rails.logger.info("[game-start] #{game.name} is now running")
    mail_players(game)
  end

  private

  def mail_players(game)
    game.game_reservations.active.find_each do |reservation|
      GameMailer.with(reservation: reservation).game_started.deliver_later
    end
  end

  def convert_reservations(game)
    game.game_reservations.active.includes(:user).find_each do |reservation|
      begin
        CountryClaim.new(game: game, user: reservation.user, name: reservation.country_name).call
        Rails.logger.info("[game-start] #{game.name}: claimed #{reservation.country_name} for user #{reservation.user.id}")
      rescue CountryClaim::Error => e
        # A failed claim is not a reason to stop the game. The player is left
        # without a country; the admin dashboard lists them as signed up
        # without one, this warning says why, and they can still join while
        # no country has left sanctuary (D-64).
        Rails.logger.warn("[game-start] #{game.name}: could not claim #{reservation.country_name} for user #{reservation.user.id}: #{e.message}")
      end
    end
  end
end
