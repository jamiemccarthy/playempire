class GameMailer < ApplicationMailer
  helper :game_mailer

  def game_starting_soon
    @reservation = params[:reservation]
    @game = @reservation.game
    @user = @reservation.user
    mail to: @user.email_address,
         subject: "#{@game.name} starts soon"
  end

  # Sent to each player when their game finishes (D-82): the reason, where
  # they placed, and every country's final standings with its player's
  # display name, which a finished game may show (D-69).
  def game_finished
    @country = params[:country]
    @game = @country.game
    @standings = Array(@game.standings).map(&:symbolize_keys)
    @players = @game.countries.includes(:user).to_h { |country| [ country.number, country.user&.display_name ] }
    place = @standings.index { |entry| entry[:number].to_i == @country.number }
    @rank = place && place + 1
    mail to: @country.user.email_address,
         subject: "#{@game.name} has ended"
  end
end
