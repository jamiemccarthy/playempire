module Admin
  class GamesController < BaseController
    include GameOptionsParams

    NO_CONTAINER_SCHEDULE = "This game has no container yet, so it has no schedule to edit.".freeze

    def index
      @games = Game.order(:id)
    end

    def new
    end

    def create
      options = game_options_from_params
      GameOrchestrator.new(options, created_by: current_user).call

      redirect_to admin_game_path(options.name),
                  notice: "Game created. Its container is starting; setup follows once it accepts connections."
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
      DeitySession.open(@game, wait: DeitySession::PAGE_WAIT) do |session|
        @nations = EmpireGateway.nations(game: @game.name, session_id: session.fetch("id")).fetch("nations")
      end
    rescue EmpireGateway::Error => e
      flash.now[:alert] = e.message
      @nations = []
    end

    def edit_schedule
      @game = Game.find_by!(name: params[:id])
      if @game.container_name
        @schedule_content = ContainerManager.new.read_config(@game.container_name, "schedule").to_s
      else
        flash.now[:alert] = NO_CONTAINER_SCHEDULE
        @schedule_content = ""
      end
    rescue ContainerManager::Error => e
      flash.now[:alert] = "Couldn't read the schedule: #{e.message}"
      @schedule_content = ""
    end

    def update_schedule
      @game = Game.find_by!(name: params[:id])
      content = params.expect(game: [ :schedule_content ]).fetch(:schedule_content)

      unless @game.container_name
        flash.now[:alert] = NO_CONTAINER_SCHEDULE
        @schedule_content = content
        return render :edit_schedule, status: :unprocessable_content
      end

      GameConfig.write(@game, { "schedule" => content })
      @game.update!(update_minutes: Game.update_minutes_in_schedule(content))

      @update_info = reload_and_check
      flash.now[:notice] = "Schedule updated and reloaded."
      render :edit_schedule
    rescue EmpireGateway::Error => e
      forget_next_update
      flash.now[:alert] = "Schedule written, but reload failed: #{e.message}"
      @schedule_content = content
      render :edit_schedule, status: :unprocessable_content
    rescue ContainerManager::Error => e
      flash.now[:alert] = "Couldn't write the schedule: #{e.message}"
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
      redirect_to admin_game_path(game.name), notice: "#{game.name} is finished, and its container is being stopped."
    rescue ArgumentError => e
      redirect_to admin_game_path(game.name), alert: e.message
    end

    def start
      game = Game.find_by!(name: params[:id])
      ContainerManager.new.start(container_id: game.container_name)
      game.record_start!
      redirect_to admin_game_path(game.name), notice: "Container started."
    rescue ContainerManager::Error => e
      redirect_to admin_game_path(game.name), alert: e.message
    end

    def stop
      game = Game.find_by!(name: params[:id])
      ContainerManager.new.stop(container_id: game.container_name)
      game.record_stop!
      redirect_to admin_game_path(game.name), notice: "Container stopped."
    rescue ContainerManager::Error => e
      redirect_to admin_game_path(game.name), alert: e.message
    end

    # Destroying a game deletes everything recorded about it, so it is meant to
    # be rare: finishing a game keeps its history. The admin types the game's
    # name to confirm. The row goes first; jobs then remove the container and
    # its volumes, and the archives in R2, so a failure in either is retried and
    # never leaves a row behind.
    def destroy
      game = Game.find_by!(name: params[:id])
      unless params[:confirm_name] == game.name
        return redirect_to admin_game_path(game.name), alert: "Type the game's name to destroy it."
      end

      container_name = game.container_name
      game.destroy!
      GameContainerRemovalJob.perform_later(container_name) if container_name
      GameBackupRemovalJob.set(wait: GameBackupRemovalJob::WAIT).perform_later(game.id)
      redirect_to admin_games_path, notice: "#{game.name} destroyed.", status: :see_other
    rescue ActiveRecord::RecordNotDestroyed, ActiveRecord::InvalidForeignKey => e
      redirect_to admin_game_path(game.name), alert: "Couldn't destroy #{game.name}: #{e.message}"
    end

    private

    def container_status_for(game)
      manager = ContainerManager.new
      case manager.availability
      when :service_unreachable then return "game-containers service unreachable"
      when :docker_unreachable then return "Docker unreachable"
      end
      return "no container" unless game.container_name

      # Match by the name the Game row stores, not a label: the name is set at
      # creation and never depends on how the container was built.
      manager.status_for(game.container_name) || "not found"
    end

    def reload_and_check
      DeitySession.open(@game, wait: DeitySession::PAGE_WAIT) do |session|
        EmpireGateway.run_command(game: @game.name, session_id: session.fetch("id"), line: "reload")
        batch = EmpireGateway.run_command(game: @game.name, session_id: session.fetch("id"), line: "xdump updates *")
        refresh_clock(session)
        parse_update_info(batch)
      end
    end

    # Reads the new next update onto the game row now, so every play page's
    # clock moves at once rather than at the next refresh status run. A failure
    # here is only logged, and left to that run.
    def refresh_clock(session)
      return unless @game.running?

      GameStatusRefresher.new(@game).refresh(session)
    rescue EmpireGateway::Error => e
      Rails.logger.warn("[schedule-edit] #{@game.name}: clock not refreshed: #{e.class}: #{e.message}")
      forget_next_update
    end

    # The stored time may be from the old schedule. GameStatusRefreshJob reads a
    # game with none on its next run, within a minute.
    def forget_next_update
      @game.update!(next_update_at: nil)
    end

    def parse_update_info(batch)
      lines = (batch["lines"] || []).map { |line| (line["runs"] || []).map { |run| run["text"] }.join }
      lines.select { |line| line.start_with?("XDUMP") }.first&.then { |l| l.sub(/\s*$/, "") } || "(no output)"
    end
  end
end
