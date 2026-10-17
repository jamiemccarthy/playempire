# Creates a complete, playable game from a set of options.
#
# This is the end-to-end path: one call that produces a container, boots
# it, creates the Game row, renders the config files, sets up the countries,
# and verifies the result. Everything that must agree — the container's env,
# the econfig file, the schedule file, and the Game row — comes from one
# GameOptions object, so they cannot drift.
#
# Usage from the Rails console:
#
#   options = GameOptions.new(name: "beta", num_countries: 3)
#   GameOrchestrator.new(options).call
#
# The orchestrator does not start the update clock. `GameSetup` (called at
# the end) creates countries and verifies logins, but the schedule file
# controls when updates fire. A game with no starts_at starts updates
# immediately; one with a starts_at waits.
class GameOrchestrator
  class Error < StandardError; end

  attr_reader :game, :log

  def initialize(options, container_manager: ContainerManager.new)
    @options = options
    @container_manager = container_manager
    @log = []
  end

  def call
    raise Error, "game '#{options.name}' already exists" if Game.exists?(name: options.name)

    create_game_row
    render_config_files
    create_and_start_container
    wait_for_container_ready
    enqueue_setup

    note "game '#{options.name}' created and container started"
    @game
  end

  private

  attr_reader :options

  # The exists? check in #call doesn't hold a lock, so a second admin
  # creating the same name at the same moment gets past it and loses here,
  # to the uniqueness validation or the unique index on games.name.
  def create_game_row
    @game = Game.create!(options.game_attributes)
    note "created Game row (id=#{@game.id}, status=#{@game.status})"
  rescue ActiveRecord::RecordNotUnique
    raise Error, "game '#{options.name}' already exists"
  rescue ActiveRecord::RecordInvalid => e
    raise Error, e.record.errors.of_kind?(:name, :taken) ? "game '#{options.name}' already exists" : e.message
  end

  def render_config_files
    dir = config_dir
    FileUtils.mkdir_p(dir)

    File.write(dir.join("econfig"), options.econfig_content)
    File.write(dir.join("schedule"), ScheduleRenderer.new(options).render)
    FileUtils.cp(Rails.root.join("config/empire/pre_update_hook"), dir.join("pre_update_hook"))
    FileUtils.chmod(0o755, dir.join("pre_update_hook"))

    note "rendered config files to #{dir}"
  end

  def create_and_start_container
    container_id = @container_manager.create(
      game_id: @game.id,
      name: container_name,
      env: options.container_env,
      config_dir: config_dir.to_s
    )

    @game.update!(container_name: container_name, empire_host: container_name, empire_port: 6665)
    @container_id = container_id
    note "created container #{container_id} (name=#{container_name})"

    @container_manager.start(container_id: container_id)
    note "started container"
  end

  def wait_for_container_ready
    # The container's entrypoint runs `files -f` and `fairland` on first boot,
    # which takes a few seconds. Wait until the server is accepting connections
    # by checking the container's logs for the "ready" banner.
    deadline = Time.now + 60
    loop do
      break if container_ready?

      if Time.now > deadline
        raise Error, "container #{container_name} did not become ready within 60 seconds"
      end
      sleep 2
    end
    note "container is accepting connections"
  end

  def container_ready?
    output = @container_manager.logs(container_name: container_name)
    output.include?("Listening on")
  end

  def enqueue_setup
    GameSetupJob.perform_later(@game)
    note "enqueued GameSetupJob"
  end

  def container_name
    ContainerManager.container_name(@game.id)
  end

  def config_dir
    Rails.root.join("tmp/empire-configs/#{options.name}")
  end

  def note(message)
    @log << message
    Rails.logger.info("[game-orchestrator] #{options.name}: #{message}")
  end
end
