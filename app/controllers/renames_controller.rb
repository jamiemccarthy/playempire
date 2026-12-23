# A claimed country's one free rename. See CountryRename.
#
# Behind the `:f202608_country_rename` Flipper flag, off by default — claiming
# already lets a player choose their name once, and whether to offer a second
# one for free is a judgment call, not something this feature ships deciding
# for you. Enable in production with `kamal console`, then at the Rails
# console prompt: `Flipper.enable(:f202608_country_rename)`.
class RenamesController < ApplicationController
  before_action :set_game
  before_action :enforce_feature_enabled
  before_action :set_country
  before_action :refuse_while_closed, only: :create

  def new
  end

  def create
    @name = params.expect(country: [ :name ]).fetch(:name).to_s.strip
    CountryRename.new(country: @country, name: @name).call

    redirect_to game_play_path(@game), notice: "Your country is now called #{@name}."
  rescue CountryRename::Error, EmpireGateway::Error => e
    Rails.logger.warn("[rename] #{@game.name} country #{@country.id}: #{e.class}: #{e.message}")
    flash.now[:alert] = e.message
    render :new, status: :unprocessable_content
  end

  private

  def set_game
    @game = Game.find_by!(name: params[:game_name])
  end

  def enforce_feature_enabled
    redirect_to game_play_path(@game) unless Flipper.enabled?(:f202608_country_rename)
  end

  # A rename changes the country in Empire, so it waits for the game to open (D-91).
  def refuse_while_closed
    return if @game.open_for_play?

    redirect_to game_play_path(@game), alert: "The game is closed right now. Rename your country once it opens."
  end

  def set_country
    @country = @game.country_for(current_user)

    if @country.nil?
      redirect_without_country(@game)
    elsif @country.renamed?
      redirect_to game_play_path(@game), alert: "#{@country.name} has already used its one free rename."
    end
  end
end
