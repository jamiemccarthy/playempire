# Finds the signed-in player's country in a game and opens (or reuses) its
# gateway session, for any controller scoped to `/games/:game_name/...`.
#
# Shared by PlaysController and MapsController, both of which need the same
# country before doing anything else.
module EmpireSessionScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_game_and_country
    before_action :open_empire_session
  end

  private

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    return if @country

    redirect_without_country(@game)
  end

  def open_empire_session
    @session = EmpireSession.from_gateway(
      EmpireGateway.open_session(
        game: @game.name,
        country: @country.gateway_name,
        password: @country.empire_password,
        journal_after: Command.where(game: @game, country: @country).maximum(:sequence) || 0
      )
    )
  end
end
