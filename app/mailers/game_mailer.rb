class GameMailer < ApplicationMailer
  helper :game_mailer

  def game_starting_soon
    @reservation = params[:reservation]
    @game = @reservation.game
    @user = @reservation.user
    mail to: @user.email_address,
         subject: "#{@game.name} starts soon"
  end

  # Sent to each player who reserved a seat, once the game starts: the
  # country they were given, or how to join if their claim failed.
  def game_started
    @reservation = params[:reservation]
    @game = @reservation.game
    @user = @reservation.user
    @country = @game.countries.find_by(user: @user)
    mail to: @user.email_address,
         subject: "#{@game.name} has started"
  end

  # Sent to each player who reserved a seat when the game is ended before it
  # started (D-85): the reason, and that it won't be played.
  def game_called_off
    @reservation = params[:reservation]
    @game = @reservation.game
    mail to: @reservation.user.email_address,
         subject: "#{@game.name} won't be played"
  end

  # Sent to a game's creator when it has gone Game::IDLE_WARNING_AFTER without
  # a command (D-90): when it will be ended, and how to keep it going.
  def idle_warning
    @game = params[:game]
    mail to: @game.created_by.email_address,
         subject: "#{@game.name} will end soon unless someone plays"
  end

  # Sent when an idle game ends, to its creator if they hold no country in it
  # and so don't get game_finished (D-90).
  def idled_out
    @game = params[:game]
    mail to: @game.created_by.email_address,
         subject: "#{@game.name} has ended"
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
