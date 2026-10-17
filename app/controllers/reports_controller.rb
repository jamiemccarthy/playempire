# Reporting a message to the game's moderators (D-41). The report snapshots the
# message at report time, so flagging is permanent even if the message later
# changes or goes away. This action only records the report; the moderator's
# queue to work it through is Admin::ModerationController.
class ReportsController < ApplicationController
  before_action :set_game_and_country

  def create
    message = @game.messages.find_by(id: params[:id])
    Report.capture(recordable: message, reporter: current_user) if message
    redirect_to game_messages_path(@game)
  end

  private

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    redirect_to(game_claim_path(@game)) unless @country
  end
end
