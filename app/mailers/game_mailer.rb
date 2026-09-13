class GameMailer < ApplicationMailer
  def game_starting_soon
    @reservation = params[:reservation]
    @game = @reservation.game
    @user = @reservation.user
    mail to: @user.email_address,
         subject: "#{@game.name} starts soon"
  end
end
