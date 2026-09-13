# Reserving a seat in a game that has not started yet.
#
# A reservation is a player's claim on a country before the game's update
# clock starts. At the start time, GameStartJob converts each reservation
# into a claimed country via CountryClaim. Until then, the player sees a
# countdown and can cancel.
class ReservationsController < ApplicationController
  before_action :set_game
  before_action :require_pending_game

  def create
    unless @game.seats_available?
      redirect_to games_path, alert: "#{@game.name} is full."
      return
    end

    name = params.expect(reservation: [ :country_name ]).fetch(:country_name).to_s.strip

    reservation = GameReservation.create!(
      game: @game,
      user: current_user,
      country_name: name
    )

    redirect_to games_path, notice: "Reserved #{reservation.country_name} in #{@game.name}."
  rescue ActiveRecord::RecordInvalid => e
    redirect_to games_path, alert: e.record.errors.full_messages.to_sentence
  rescue ActiveRecord::RecordNotUnique
    redirect_to games_path, alert: "You already have a reservation in #{@game.name}."
  end

  def destroy
    reservation = @game.reservation_for(current_user)
    if reservation
      reservation.cancel!
      redirect_to games_path, notice: "Reservation in #{@game.name} cancelled."
    else
      redirect_to games_path
    end
  end

  private

  def set_game
    @game = Game.find_by!(name: params[:game_name])
  end

  def require_pending_game
    return if @game.pending?

    redirect_to games_path, alert: "#{@game.name} is not accepting reservations."
  end
end
