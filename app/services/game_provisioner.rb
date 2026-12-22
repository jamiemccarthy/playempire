# Gives a newly created game its Empire container: renders the config files,
# builds the world, creates and starts the container, and once it accepts
# connections stores the capital plan and queues GameSetupJob. Run by GameProvisionJob, never from a request.
#
# Every step can run again. The job runs this once per readiness check, so a
# second run finds the files written, the world built, the container created
# and started, and goes straight to asking whether it is ready.
class GameProvisioner
  class Error < StandardError; end

  # The container is up but not yet accepting connections. The server reads
  # the world's tables before it listens, which takes a moment.
  class NotReady < Error; end

  attr_reader :game, :log

  def initialize(game, options, container_manager: ContainerManager.new)
    @game = game
    @options = options
    @container_manager = container_manager
    @log = []
  end

  def call
    return if ended?

    render_config_files
    create_world
    create_container
    return if ended?

    @container_manager.start(container_id: container_name)
    raise NotReady, "container #{container_name} is not accepting connections yet" unless container_ready?

    note "container is accepting connections"
    store_capitals
    GameSetupJob.perform_later(game)
    note "enqueued GameSetupJob"
  end

  private

  attr_reader :options

  def render_config_files
    GameConfig.write(
      game,
      {
        "econfig" => options.econfig_content,
        "ship_types" => options.ship_types_content,
        "schedule" => ScheduleRenderer.new(options, anchor: game.created_at).render
      },
      manager: @container_manager
    )
    note "wrote config files to #{container_name}-config"
  end

  # fairland writes newcap_script last, so a data volume that has one holds a
  # finished world, which `files -f` would wipe. Without one, nothing worth
  # keeping is there: either nothing ran yet, or a run stopped partway.
  # Keeps the script it reads, for store_capitals.
  def create_world
    @newcap_script = @container_manager.read_newcap_script(container_name)
    return note "world already built" if @newcap_script

    @container_manager.create_world(container_name, options.fairland_args)
    note "built the world in #{container_name}-data"
    @newcap_script = @container_manager.read_newcap_script(container_name)
  end

  # A run that created the container and then failed before recording it
  # finds the container by name rather than creating a second.
  def create_container
    unless @container_manager.status_for(container_name)
      @container_manager.create(game_id: game.id, env: options.container_env)
      note "created container #{container_name}"
    end

    host, port = ContainerManager.endpoint_for(game.id)
    game.update!(container_name: container_name, empire_host: host, empire_port: port)
  end

  # Fairland's capital placements exist only in the newcap_script it wrote
  # into the world's data volume, so they are copied to Postgres once, here,
  # and setup reads them from there (D-22). One capital per continent, and
  # each country gets a continent, so any other count means the world isn't
  # the one these options describe.
  def store_capitals
    return note "capital plan already stored" if game.planned_capitals.exists?

    capitals = CapitalPlan.parse(@newcap_script)
    if capitals.size != options.num_countries
      raise Error, "#{container_name}'s world has #{capitals.size} capitals; the game expects #{options.num_countries}"
    end

    PlannedCapital.transaction do
      capitals.each { |capital| game.planned_capitals.create!(number: capital.number, x: capital.x, y: capital.y) }
    end
    note "stored #{capitals.size} capitals"
  end

  # The player who created a pending game can end it while this is still
  # running (D-85). Reads the row fresh, and stops any container already
  # recorded, so an ended game is never left with one running.
  def ended?
    return false unless game.reload.finished?

    GameContainerStopJob.perform_later(game) if game.container_name
    note "game was ended before provisioning finished"
    true
  end

  def container_ready?
    @container_manager.logs(container_name: container_name).include?("Listening on")
  end

  def container_name
    ContainerManager.container_name(game.id)
  end

  def note(message)
    @log << message
    Rails.logger.info("[game-provisioner] #{game.name}: #{message}")
  end
end
