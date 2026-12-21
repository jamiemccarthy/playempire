# Sends a single reminder email to each player who reserved a seat in a
# game, a fixed time before the game starts. Idempotent: if the job runs
# twice (a retry, or a re-enqueue after a schedule change), each player
# gets at most one email, tracked by `reminded_at` on the reservation.
class GameReminderJob < ApplicationJob
  queue_as :default

  def perform(game)
    return if game.starts_at.nil? || game.starts_at <= Time.current
    return unless game.pending? # ended before it started (D-85)

    game.game_reservations.pending_reminder.find_each do |reservation|
      GameMailer.with(reservation: reservation).game_starting_soon.deliver_later
      reservation.update!(reminded_at: Time.current)
    end
  end
end
