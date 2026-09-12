module Admin
  class GamesController < BaseController
    def index
      @games = Game.order(:id)
    end

    def new
    end

    def create
      params.expect(game: %i[name num_countries world_x world_y etu_per_update
                              update_minutes blitz starts_at ends_at ending_rule])
      options = GameOptions.new(
        name: params[:game][:name],
        num_countries: params[:game][:num_countries].to_i,
        world_x: params[:game][:world_x].to_i,
        world_y: params[:game][:world_y].to_i,
        etu_per_update: params[:game][:etu_per_update].to_i,
        update_minutes: params[:game][:update_minutes].to_i,
        blitz: params[:game][:blitz] == "1",
        starts_at: parse_time(params[:game][:starts_at]),
        ends_at: parse_time(params[:game][:ends_at]),
        ending_rule: params[:game][:ending_rule].presence
      )
      orchestrator = GameOrchestrator.new(options)
      orchestrator.call

      redirect_to admin_game_path(options.name), notice: "Game created."
    rescue GameOptions::Invalid, GameOrchestrator::Error => e
      flash.now[:alert] = e.message
      render :new, status: :unprocessable_content
    end

    def show
      @game = Game.find_by!(name: params[:id])
      @container_status = container_status_for(@game)
    end

    def nations
      @game = Game.find_by!(name: params[:id])
      session = EmpireGateway.open_session(
        game: @game.name,
        country: Game::DEITY_NAME,
        password: @game.deity_login_password,
        deity: true
      )
      @nations = EmpireGateway.nations(game: @game.name, session_id: session.fetch("id")).fetch("nations")
    rescue EmpireGateway::Error => e
      flash.now[:alert] = e.message
      @nations = []
    ensure
      EmpireGateway.close_session(game: @game.name, session_id: session.fetch("id")) if session
    end

    def start
      game = Game.find_by!(name: params[:id])
      ContainerManager.new.start(container_id: game.container_name)
      redirect_to admin_game_path(game.name), notice: "Container started."
    rescue ContainerManager::Error => e
      redirect_to admin_game_path(game.name), alert: e.message
    end

    def stop
      game = Game.find_by!(name: params[:id])
      ContainerManager.new.stop(container_id: game.container_name)
      redirect_to admin_game_path(game.name), notice: "Container stopped."
    rescue ContainerManager::Error => e
      redirect_to admin_game_path(game.name), alert: e.message
    end

    def destroy
      game = Game.find_by!(name: params[:id])
      if game.container_name
        ContainerManager.new.destroy(container_id: game.container_name)
      end
      game.destroy
      redirect_to admin_games_path, notice: "Game destroyed."
    rescue ContainerManager::Error => e
      redirect_to admin_games_path, alert: e.message
    end

    private

    def parse_time(value)
      return nil if value.blank?
      Time.zone.parse(value)
    end

    def container_status_for(game)
      manager = ContainerManager.new
      return "docker unreachable" unless manager.available?
      return "no container" unless game.container_name

      container = manager.list.find { |c| c[:labels]["empire.game_id"] == game.id.to_s }
      container ? container[:status] : "not found"
    end
  end
end
