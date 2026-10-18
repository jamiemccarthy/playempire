require "open3"
require "json"
require "securerandom"

# Talks to Docker to manage Empire game containers.
#
# Each container is labeled with `empire.game_id` so the reconciler can find
# them. The container name is stored on the Game row.
#
# Uses the `docker` CLI rather than the Docker HTTP API, because the Docker
# socket is a Unix domain socket and Ruby's stdlib has no Net::HTTP::Unix.
# The CLI handles the socket natively.
#
# In production, `DOCKER_HOST` points the CLI at the socket proxy accessory,
# which allows only CONTAINERS, VOLUMES and INFO. EXEC is denied, so
# `list_archives` (which uses `docker exec`) returns [] there. In development,
# the CLI talks to the local Docker daemon directly.
#
# The class is deliberately thin: it creates, starts, stops, destroys, and
# lists containers. It never takes an image name, command, or mount from its
# caller; the template is fixed here.
#
# A game's config files (econfig, schedule) live on a named volume,
# `<name>-config`, which `write_config` fills from a short-lived container. A bind mount would name a path on the Docker host, and in
# production the web process isn't on the host: it reaches Docker through the
# socket proxy, so a path inside its own container means nothing there.
#
# How the gateway reaches a game depends on where the gateway runs. With
# EMPIRE_CONTAINER_NETWORK set (production: `playempire-games`, which only the
# gateway shares), the container joins that network and the gateway connects
# to it by name. Without it (development, where the gateway runs on the host),
# the container publishes port 6665 on 127.0.0.1 at DEV_PORT_BASE + the
# game's id.
#
# Two images: the game image holds Empire's programs and no shell, and the
# tools image holds a shell for the short-lived helpers that write and read
# files in a game's volumes. Both come from empserver-docker's Dockerfile.
class ContainerManager
  class Error < StandardError; end
  class NotFound < Error; end

  # The image every game container runs. In production this is the pinned
  # ghcr.io image. In development, falls back to the locally-built image.
  PRODUCTION_IMAGE = "ghcr.io/jamiemccarthy/empserver:sha-da6b8b4562b6e1f3ddcec39b71b49b608a843f35".freeze
  DEV_IMAGE = "empserver:4.4.1".freeze
  # The image the short-lived helpers run, built from the same commit.
  PRODUCTION_TOOLS_IMAGE = "ghcr.io/jamiemccarthy/empserver:tools-sha-da6b8b4562b6e1f3ddcec39b71b49b608a843f35".freeze
  DEV_TOOLS_IMAGE = "empserver:tools".freeze

  # Resource limits per container. These are ceilings, not reservations: they
  # keep one runaway game from taking the VM. Measured on 2026-10-17, a 64x32
  # game peaked at 3 MB for emp_server and 10 MB for the whole container
  # (backup tar and page cache included) over 38 hours of 10-minute updates.
  # The world files grow with sectors and countries, so a much larger world
  # still fits; reaching the limit kills the server, possibly mid-update.
  MEMORY_LIMIT = "64m".freeze
  CPU_LIMIT = "1.0".freeze

  # Applied to every container this class runs, games and short-lived
  # helpers alike. The image already runs as an unprivileged user; these take
  # away what that user could still reach for. No Linux capabilities, and no
  # gaining any through a setuid binary. A read-only filesystem except the
  # mounted volumes, where everything the server and the backup hook write
  # lives. A ceiling on processes (the server is one process; the hook adds a
  # few while it runs). No core dumps, which would put the deity password and
  # every country's password on disk (D-20).
  SECURITY_OPTIONS = %w[
    --cap-drop ALL
    --security-opt no-new-privileges
    --read-only
    --pids-limit 64
    --ulimit core=0
  ].freeze

  # The label every game container carries.
  GAME_LABEL = "empire.game_id".freeze

  # The prefix for container and volume names.
  NAME_PREFIX = "playempire-game".freeze

  # Each game container mounts one named volume per suffix: <name>-data,
  # <name>-backup, <name>-config.
  VOLUME_SUFFIXES = %w[data backup config].freeze

  # Where the image reads its config files from, and keeps the world.
  CONFIG_DIR = "/usr/local/etc/empire".freeze
  DATA_DIR = "/usr/local/var/empire".freeze

  # The port Empire listens on inside every game container.
  EMPIRE_PORT = 6665

  # In development, a game's Empire port on 127.0.0.1 is this plus its id.
  DEV_PORT_BASE = 20_000

  def initialize(image: nil, tools_image: nil)
    @image = image || default_image
    @tools_image = tools_image || default_tools_image
  end

  # [T] How long `docker info` may take before Docker counts as unreachable.
  AVAILABILITY_TIMEOUT = 3

  # Whether Docker is reachable. The reconciler uses this to skip silently
  # when Docker is not installed (e.g., in CI or on a fresh dev machine). A
  # Docker that doesn't answer within AVAILABILITY_TIMEOUT counts as
  # unreachable, so a hung daemon or proxy can't hang a job or a page.
  def available?
    pid = Process.spawn("docker", "info", out: File::NULL, err: File::NULL)
    deadline = Time.now + AVAILABILITY_TIMEOUT
    loop do
      _, status = Process.wait2(pid, Process::WNOHANG)
      return status.success? if status

      if Time.now >= deadline
        Process.kill("KILL", pid)
        Process.wait(pid)
        return false
      end
      sleep 0.05
    end
  rescue Errno::ENOENT
    false
  end

  # The full container name for a game, using its numeric primary key:
  # playempire-game-<id>. Its volumes add a suffix from VOLUME_SUFFIXES:
  # playempire-game-<id>-data, and so on.
  def self.container_name(game_id)
    "#{NAME_PREFIX}-#{game_id}"
  end

  # Where the gateway reaches a game's Empire server: [host, port]. See the
  # class comment for the two cases.
  def self.endpoint_for(game_id)
    if container_network
      [ container_name(game_id), EMPIRE_PORT ]
    else
      [ "127.0.0.1", DEV_PORT_BASE + game_id ]
    end
  end

  def self.container_network = ENV["EMPIRE_CONTAINER_NETWORK"].presence

  # Create a container for a game. Returns the container id.
  # `env` is the hash from GameOptions#container_env. Write its config files
  # with `write_config`, and build the world with `create_world`, first.
  def create(game_id:, env:)
    name = self.class.container_name(game_id)
    args = %W[
      create
      --name #{name}
      --label #{GAME_LABEL}=#{game_id}
      --restart unless-stopped
      --memory #{MEMORY_LIMIT}
      --cpus #{CPU_LIMIT}
      -v #{name}-config:#{CONFIG_DIR}:ro
      -v #{name}-data:#{DATA_DIR}
      -v #{name}-backup:/backup
    ] + SECURITY_OPTIONS

    env.each { |k, v| args << "-e" << "#{k}=#{v}" }
    if (network = self.class.container_network)
      args << "--network" << network
    else
      args << "-p" << "127.0.0.1:#{DEV_PORT_BASE + game_id}:#{EMPIRE_PORT}"
    end

    args << @image

    output, status = run_docker(*args)
    raise Error, "Docker refused to create container: #{output}" unless status.success?

    # `docker create` prints the container id with a leading whitespace.
    output.strip
  end

  def start(container_id:)
    output, status = run_docker("start", container_id)
    raise Error, "Docker refused to start #{container_id}: #{truncate(output)}" unless status.success?
  end

  def stop(container_id:)
    output, status = run_docker("stop", "-t", "30", container_id)
    raise NotFound, "Container #{container_id} not found" if output.include?("No such container")
    raise Error, "Docker refused to stop #{container_id}: #{output}" unless status.success?
  end

  def destroy(container_id:)
    output, status = run_docker("rm", "-f", "-v", container_id)
    raise NotFound, "Container #{container_id} not found" if output.include?("No such container")
    raise Error, "Docker refused to destroy #{container_id}: #{truncate(output)}" unless status.success?
  end

  # Remove a game container's named volumes (see `create`). `docker rm -v`
  # removes only anonymous volumes, so these go separately. A volume that is
  # already gone is not an error.
  def remove_volumes(container_name)
    refuse_unless_game_container(container_name, "remove volumes of")

    names = VOLUME_SUFFIXES.map { |suffix| "#{container_name}-#{suffix}" }
    output, status = run_docker("volume", "rm", "--force", *names)
    raise Error, "Docker refused to remove the volumes of #{container_name}: #{truncate(output)}" unless status.success?
  end

  # List all containers labeled with empire.game_id. Returns an array of
  # hashes with :id, :name, :labels, and :status. (A container in an old
  # deployment predating the label has an empty :labels hash, so match by
  # :name rather than the label when a specific container is wanted.)
  def list
    output, status = run_docker(
      "ps", "-a",
      "--filter", "label=#{GAME_LABEL}",
      "--format", "{{.ID}}\t{{.Names}}\t{{.Label \"empire.game_id\"}}\t{{.Status}}"
    )
    return [] unless status.success?

    output.lines.map do |line|
      id, names, game_id, status_raw = line.chomp.split("\t", 4)
      labels = {}
      labels[GAME_LABEL] = game_id unless game_id.to_s.empty?
      {
        id: id,
        name: names.to_s.sub(%r{\A/}, ""),
        labels: labels,
        status: parse_status(status_raw)
      }
    end
  end

  # The Docker status ("running", "exited", ...) of one named container,
  # or nil when no such container exists. A name is the stable handle a Game
  # row stores (playempire-game-<id>); unlike a label it never depends on
  # how or when the container was created.
  def status_for(container_name)
    output, status = run_docker("inspect", "--format", "{{.State.Status}}", container_name)
    return nil unless status.success?

    output.strip
  end

  # Inspect a single container, returning its full info.
  def inspect(container_id:)
    output, status = run_docker("inspect", container_id)
    raise NotFound, "Container #{container_id} not found" unless status.success?

    JSON.parse(output).first
  end

  # Return the container's log output (stdout + stderr combined). Pass
  # `since:` to limit to recent output (e.g. "20m" for the last 20 minutes).
  def logs(container_name:, since: nil)
    args = [ "logs" ]
    args += [ "--since", since ] if since
    args << container_name
    output, _status = run_docker(*args)
    output
  rescue Error
    ""
  end

  # List archive files in a game's /backup volume by exec-ing into the
  # running container. Returns an array of {name:, timestamp:, game_id:}
  # hashes sorted newest-first, or an empty array if the container is not
  # running or has no archives.
  #
  # Dev only: the production socket proxy blocks EXEC, so this
  # returns [] in production. `read_newest_archive` is the alternative
  # that works through the proxy.
  def list_archives(container_name:)
    output, status = run_docker(
      "exec", container_name,
      "sh", "-c", "ls -t /backup/*.tar.gz 2>/dev/null"
    )
    return [] unless status.success?

    gid = parse_game_id(container_name)
    files = output.lines.map(&:chomp).reject(&:empty?)
    files.map do |path|
      name = File.basename(path)
      { name: name, timestamp: parse_archive_timestamp(name), game_id: gid }
    end
  rescue Error
    []
  end

  # Read the newest archive from a game's backup volume. Returns a hash
  # with :name and :data (the file contents as a String), or nil if there
  # are no archives. Raises Error, with Docker's message, when it can't look.
  #
  # Uses a one-shot container (create, start --attach, rm) instead of
  # `docker exec`, because the socket proxy denies EXEC in production.
  # The one-shot container has no network, mounts the backup volume read-only
  # and runs a script that finds the newest archive, prints its filename on the
  # first line, then writes the file contents to stdout.
  def read_newest_archive(container_name:)
    temp_name = "#{container_name}-read-#{Process.pid}-#{SecureRandom.hex(4)}"
    script = "f=$(ls -t /backup/*.tar.gz 2>/dev/null | head -1)" \
             " && { [ -z \"$f\" ] || { basename \"$f\" && cat \"$f\"; }; }"

    output, status = run_docker(
      "create", "--name", temp_name, "--network", "none", "--memory", MEMORY_LIMIT, *SECURITY_OPTIONS,
      "-v", "#{container_name}-backup:/backup:ro",
      @tools_image,
      "sh", "-c", script
    )
    raise Error, "Docker refused to create a reader for #{container_name}: #{truncate(output)}" unless status.success?

    container_id = output.strip
    begin
      # Stdout carries the archive, so only stderr ever goes into an error.
      captured, errors, status = run_docker_separately("start", "--attach", container_id)
      raise Error, "Reading #{container_name}'s archives failed: #{truncate(errors)}" unless status.success?
      return nil if captured.empty?

      # The first line of stdout is the archive's filename (e.g.
      # 20260913T142300Z.tar.gz); the rest is the file contents.
      archive_name = captured.lines.first.chomp
      data = captured.bytes[(captured.lines.first.bytesize)..-1]&.pack("C*")
      return nil if archive_name.empty? || data.nil? || data.empty?

      { name: archive_name, data: data }
    ensure
      run_docker("rm", container_id)
    end
  end

  # Write files onto a game's config volume, creating the volume if needed.
  # `files` maps a file name to its contents; names in `executable` get mode
  # 0755, the rest 0644. Each file is written beside its final name and moved
  # into place, so the server never reads half of one.
  #
  # The contents travel to the short-lived container as base64 environment
  # variables, which needs nothing from Docker but create, start, wait and
  # logs. They are config, never secrets: the passwords live in Postgres.
  def write_config(container_name, files, executable: [])
    refuse_unless_game_container(container_name, "write config for")

    env = {}
    script = +"set -e\n"
    files.each_with_index do |(file, content), index|
      raise Error, "Refusing to write config file #{file.inspect}" unless file.to_s.match?(/\A[a-z_]+\z/)

      env["CONFIG_FILE_#{index}"] = [ content ].pack("m0") # base64, no newlines
      mode = executable.include?(file) ? "0755" : "0644"
      script << "printf %s \"$CONFIG_FILE_#{index}\" | base64 -d > /volume/.#{file}.new\n"
      script << "chmod #{mode} /volume/.#{file}.new\n"
      script << "mv /volume/.#{file}.new /volume/#{file}\n"
    end

    run_briefly(container_name, "#{container_name}-config:/volume", script, env: env)
  end

  # One config file's contents, or nil when the volume doesn't have it.
  def read_config(container_name, file)
    refuse_unless_game_container(container_name, "read config for")
    raise Error, "Refusing to read config file #{file.inspect}" unless file.to_s.match?(/\A[a-z_]+\z/)

    read_volume_file(container_name, "config", file)
  end

  # fairland's newcap_script from the game's data volume, which
  # `create_world` writes last; nil before it has. Its `add`
  # lines carry fairland's placeholder passwords, never real ones.
  def read_newcap_script(container_name)
    refuse_unless_game_container(container_name, "read the capital plan of")

    read_volume_file(container_name, "data", "newcap_script")
  end

  # Builds a new world in the game's data volume: `files -f` makes empty game
  # tables, then `fairland` places continents and islands and writes
  # newcap_script. Each runs in its own short-lived container of the game
  # image, which has no shell to run a script with. `files -f` starts the
  # world over, so call this only for a data volume with no newcap_script.
  # `fairland_args` are fairland's four counts and sizes, from
  # GameOptions#fairland_args.
  def create_world(container_name, fairland_args)
    refuse_unless_game_container(container_name, "create a world for")
    unless fairland_args.size == 4 && fairland_args.all? { |arg| arg.to_s.match?(/\A\d+\z/) }
      raise Error, "Refusing fairland arguments #{fairland_args.inspect}"
    end

    volumes = [ "-v", "#{container_name}-config:#{CONFIG_DIR}:ro", "-v", "#{container_name}-data:#{DATA_DIR}" ]
    run_task(container_name, @image, volumes, [ "/usr/local/sbin/files", "-f" ])
    run_task(container_name, @image, volumes,
             [ "/usr/local/sbin/fairland", "-q", "-s", "#{DATA_DIR}/newcap_script", *fairland_args.map(&:to_s) ])
  end

  private

  # A file's contents from one of the game's volumes, mounted read-only, or
  # nil when the file is absent. The leading "F" tells an empty file from a
  # missing one.
  def read_volume_file(container_name, suffix, file)
    output = run_briefly(container_name, "#{container_name}-#{suffix}:/volume:ro",
                         "if [ -e /volume/#{file} ]; then printf F; cat /volume/#{file}; fi")
    output.start_with?("F") ? output.delete_prefix("F") : nil
  end

  # Runs a shell `script` in a short-lived container of the tools image with
  # one volume mounted, and returns its standard output. A volume to write is
  # mounted at /volume, which the tools image owns as the server's uid, so a
  # new volume mounted there starts out writable and the files are the
  # server's.
  def run_briefly(container_name, volume, script, env: {})
    run_task(container_name, @tools_image, [ "-v", volume ], [ "sh", "-c", script ], env: env)
  end

  # Runs `command` in a short-lived container of `image` with `volume_args`
  # mounted, and returns its standard output. No network, the same memory
  # limit and SECURITY_OPTIONS as a game, and the image's unprivileged user.
  # Raises Error, with the command's standard error, when it exits non-zero.
  def run_task(container_name, image, volume_args, command, env: {})
    temp_name = "#{container_name}-task-#{SecureRandom.hex(4)}"
    args = [ "create", "--name", temp_name, "--network", "none", "--memory", MEMORY_LIMIT, *SECURITY_OPTIONS, *volume_args ]
    env.each { |k, v| args << "-e" << "#{k}=#{v}" }
    output, status = run_docker(*args, image, *command)
    raise Error, "Docker refused to create a task container for #{container_name}: #{truncate(output)}" unless status.success?

    begin
      output, status = run_docker("start", temp_name)
      raise Error, "Docker refused to start a task container for #{container_name}: #{truncate(output)}" unless status.success?

      exit_code, status = run_docker("wait", temp_name)
      raise Error, "Waiting on a task container for #{container_name} failed: #{truncate(exit_code)}" unless status.success?

      stdout, stderr, = run_docker_separately("logs", temp_name)
      raise Error, "A task for #{container_name} failed: #{truncate(stderr)}" unless exit_code.strip == "0"

      stdout
    ensure
      run_docker("rm", "-f", temp_name)
    end
  end

  # Only a name this class gives a container (`container_name`) is accepted,
  # so a bug can't reach any other container's volumes or anything else on
  # the host.
  def refuse_unless_game_container(container_name, action)
    return if container_name.to_s.match?(/\A#{NAME_PREFIX}-\d+\z/o)

    raise Error, "Refusing to #{action} #{container_name.inspect}: not an app-created game container"
  end

  def default_tools_image = Rails.env.production? ? PRODUCTION_TOOLS_IMAGE : DEV_TOOLS_IMAGE

  def default_image
    Rails.env.production? ? PRODUCTION_IMAGE : DEV_IMAGE
  end

  def run_docker(*args)
    Open3.capture2e("docker", *args)
  rescue Errno::ENOENT
    raise Error, "docker command not found"
  end

  # Like run_docker, but returns stdout (binary) and stderr apart.
  def run_docker_separately(*args)
    Open3.capture3("docker", *args, binmode: true)
  rescue Errno::ENOENT
    raise Error, "docker command not found"
  end

  # `docker ps --format {{.Status}}` returns strings like "Up 2 minutes" or
  # "Exited (0) 5 minutes ago". Normalize to "running" or "exited".
  def parse_status(raw)
    return "running" if raw&.start_with?("Up")
    "exited"
  end

  # Archive filenames are ISO 8601 timestamps: 20260913T142300Z.tar.gz
  def parse_archive_timestamp(name)
    match = name.match(/\A(\d{8}T\d{6}Z)\.tar\.gz\z/)
    return nil unless match

    Time.parse(match[1])
  end

  # Container names follow the pattern playempire-game-<id>. Returns the
  # numeric id, or nil if the name doesn't match.
  def parse_game_id(container_name)
    match = container_name.to_s.match(/\A#{NAME_PREFIX}-(\d+)\z/)
    match ? match[1].to_i : nil
  end

  # Cap error messages at 1 KB so a huge Docker response doesn't blow
  # up the log line.
  def truncate(text)
    text.to_s[0, 1024]
  end
end
