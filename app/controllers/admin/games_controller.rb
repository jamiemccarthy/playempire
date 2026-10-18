module Admin
  class GamesController < BaseController
    def index
      @games = Game.order(:id)
    end

    def new
    end

    def create
      params.expect(game: %i[name num_countries world_x world_y etu_per_update
                              max_btus update_minutes blitz starts_at ends_at ending_rule
                              reminder_offset_minutes])
      options = GameOptions.new(
        name: params[:game][:name],
        num_countries: params[:game][:num_countries].to_i,
        world_x: params[:game][:world_x].to_i,
        world_y: params[:game][:world_y].to_i,
        etu_per_update: params[:game][:etu_per_update].to_i,
        max_btus: params[:game][:max_btus].to_i,
        update_minutes: params[:game][:update_minutes].to_i,
        blitz: params[:game][:blitz] == "1",
        starts_at: parse_time(params[:game][:starts_at]),
        ends_at: parse_time(params[:game][:ends_at]),
        ending_rule: params[:game][:ending_rule].presence,
        reminder_offset_minutes: params[:game][:reminder_offset_minutes].to_i
      )
      orchestrator = GameOrchestrator.new(options)
      orchestrator.call

      redirect_to admin_game_path(options.name), notice: "Game created."
    rescue GameOptions::Invalid, GameOrchestrator::Error => e
      flash.now[:alert] = e.message
      @game_params = params[:game]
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

    def edit_schedule
      @game = Game.find_by!(name: params[:id])
      @schedule_content = File.read(schedule_path)
    rescue Errno::ENOENT
      @schedule_content = ""
    end

    def update_schedule
      @game = Game.find_by!(name: params[:id])
      content = params.expect(game: [ :schedule_content ]).fetch(:schedule_content)

      File.write(schedule_path, content)
      @game.update!(update_minutes: Game.update_minutes_in_schedule(content))

      @update_info = reload_and_check
      flash.now[:notice] = "Schedule updated and reloaded."
      render :edit_schedule
    rescue EmpireGateway::Error => e
      flash.now[:alert] = "Schedule written, but reload failed: #{e.message}"
      @schedule_content = content
      render :edit_schedule, status: :unprocessable_content
    # Only a container the app created has a config directory here; a Kamal
    # accessory's schedule lives in config/deploy.yml.
    rescue SystemCallError => e
      flash.now[:alert] = "Couldn't write the schedule (#{e.class.name.demodulize}). " \
                          "Only a game whose container the app created can be edited here."
      @schedule_content = content
      render :edit_schedule, status: :unprocessable_content
    end

    # Finish a running game by an admin's word (D-30, R-77).
    def finish
      game = Game.find_by!(name: params[:id])
      reason = params.expect(finish: [ :reason ]).fetch(:reason).to_s.strip
      if reason.empty?
        return redirect_to admin_game_path(game.name), alert: "Give a reason for finishing the game."
      end

      GameEnder.new(game).declare(reason: reason, by: current_user)
      redirect_to admin_game_path(game.name), notice: "#{game.name} is finished."
    rescue ArgumentError => e
      redirect_to admin_game_path(game.name), alert: e.message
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

    # Destroying a game deletes everything recorded about it, so it is meant to
    # be rare: finishing a game keeps its history. The admin types the game's
    # name to confirm. The row goes first; a job then removes the container and
    # its volumes, so a Docker failure is retried and never leaves a row behind.
    def destroy
      game = Game.find_by!(name: params[:id])
      unless params[:confirm_name] == game.name
        return redirect_to admin_game_path(game.name), alert: "Type the game's name to destroy it."
      end

      container_name = game.container_name
      game.destroy!
      GameContainerRemovalJob.perform_later(container_name) if container_name
      redirect_to admin_games_path, notice: "#{game.name} destroyed.", status: :see_other
    rescue ActiveRecord::RecordNotDestroyed, ActiveRecord::InvalidForeignKey => e
      redirect_to admin_game_path(game.name), alert: "Couldn't destroy #{game.name}: #{e.message}"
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

      # Match by the name the Game row stores, not a label: the name is set at
      # creation and never depends on how the container was built.
      manager.status_for(game.container_name) || "not found"
    end

    def schedule_path
      Rails.root.join("tmp/empire-configs/#{@game.name}/schedule")
    end

    def reload_and_check
      session = EmpireGateway.open_session(
        game: @game.name,
        country: Game::DEITY_NAME,
        password: @game.deity_login_password,
        deity: true
      )
      EmpireGateway.run_command(game: @game.name, session_id: session.fetch("id"), line: "reload")
      batch = EmpireGateway.run_command(game: @game.name, session_id: session.fetch("id"), line: "xdump updates")
      parse_update_info(batch)
    ensure
      EmpireGateway.close_session(game: @game.name, session_id: session.fetch("id")) if session
    end

    def parse_update_info(batch)
      lines = (batch["lines"] || []).map { |line| (line["runs"] || []).map { |run| run["text"] }.join }
      lines.select { |line| line.start_with?("XDUMP") }.first&.then { |l| l.sub(/\s*$/, "") } || "(no output)"
    end
  end
end
