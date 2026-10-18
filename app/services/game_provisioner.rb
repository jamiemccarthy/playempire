# Gives a newly created game its Empire container: renders the config files,
# creates and starts the container, and once it accepts connections queues
# GameSetupJob. Run by GameProvisionJob, never from a request.
#
# Every step can run again. The job runs this once per readiness check, so a
# second run finds the files written, the container created and started, and
# goes straight to asking whether it is ready.
class GameProvisioner
  class Error < StandardError; end

  # The container is up but not yet accepting connections. Its entrypoint
  # runs `files -f` and `fairland` on first boot, which takes a few seconds.
  class NotReady < Error; end

  attr_reader :game, :log

  def initialize(game, options, container_manager: ContainerManager.new)
    @game = game
    @options = options
    @container_manager = container_manager
    @log = []
  end

  def call
    render_config_files
    create_container
    @container_manager.start(container_id: container_name)
    raise NotReady, "container #{container_name} is not accepting connections yet" unless container_ready?

    note "container is accepting connections"
    GameSetupJob.perform_later(game)
    note "enqueued GameSetupJob"
  end

  private

  attr_reader :options

  def render_config_files
    dir = config_dir
    FileUtils.mkdir_p(dir)

    File.write(dir.join("econfig"), options.econfig_content)
    File.write(dir.join("schedule"), ScheduleRenderer.new(options).render)
    FileUtils.cp(Rails.root.join("config/empire/pre_update_hook"), dir.join("pre_update_hook"))
    FileUtils.chmod(0o755, dir.join("pre_update_hook"))

    note "rendered config files to #{dir}"
  end

  # A run that created the container and then failed before recording it
  # finds the container by name rather than creating a second.
  def create_container
    unless @container_manager.status_for(container_name)
      @container_manager.create(
        game_id: game.id,
        name: container_name,
        env: options.container_env,
        config_dir: config_dir.to_s
      )
      note "created container #{container_name}"
    end

    game.update!(container_name: container_name, empire_host: container_name, empire_port: 6665)
  end

  def container_ready?
    @container_manager.logs(container_name: container_name).include?("Listening on")
  end

  def container_name
    ContainerManager.container_name(game.id)
  end

  def config_dir
    Rails.root.join("tmp/empire-configs/#{game.name}")
  end

  def note(message)
    @log << message
    Rails.logger.info("[game-provisioner] #{game.name}: #{message}")
  end
end
