class PlaysController < ApplicationController
  before_action :set_game_and_country

  # Everything the gateway can refuse arrives as one of these. None of them is
  # a bug in this app: the gateway restarts, Empire declines a command, the
  # private network hiccups. Say so and let the player try again.
  rescue_from EmpireGateway::Error, with: :report_gateway_trouble

  def show
    @session = EmpireGateway.open_session(
      game: @game.name,
      country: @country.gateway_name,
      password: @country.empire_password
    )
    @stream = EmpireOutputBroadcast.stream_name(
      game: @game.name, country: @country.gateway_name
    )
  end

  def create
    line = params.expect(command: [ :line ]).fetch(:line).to_s.strip
    return head :no_content if line.empty?

    session = EmpireGateway.open_session(
      game: @game.name,
      country: @country.gateway_name,
      password: @country.empire_password
    )

    # Empire never sends a command back, so the transcript would show answers
    # with no questions. Echo it before sending, so the player sees it land
    # even if the command takes a moment.
    EmpireOutputBroadcast.echo(
      game: @game.name, country: @country.gateway_name, line: line
    )
    EmpireGateway.send_line(game: @game.name, session_id: session.fetch("id"), line: line)

    head :no_content
  end

  private

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    return if @country

    redirect_to root_path, alert: "You have no country in that game."
  end

  def report_gateway_trouble(error)
    Rails.logger.warn("[play] #{error.class}: #{error.message}")

    respond_to do |format|
      format.turbo_stream do
        EmpireOutputBroadcast.deliver(
          game: @game.name,
          country: @country.gateway_name,
          payload: { kind: "refused", text: error.message }
        )
        head :no_content
      end
      format.html { redirect_to root_path, alert: error.message }
    end
  end
end
