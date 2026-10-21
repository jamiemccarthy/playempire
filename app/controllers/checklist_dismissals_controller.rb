# Dismisses the first-session checklist for the signed-in player's own country
# (R-104). The dismissal time is stored on the country, so the checklist stays
# gone on every device. No Empire session is needed.
class ChecklistDismissalsController < ApplicationController
  before_action :set_game_and_country

  def create
    @country.update_columns(checklist_dismissed_at: Time.current) unless @country.checklist_dismissed_at
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace(EmpireOutputBroadcast::CHECKLIST,
          partial: "plays/checklist", locals: { country: @country })
      end
      format.html { redirect_to game_play_path(@game), status: :see_other }
    end
  end

  private

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    redirect_without_country(@game) unless @country
  end
end
