require "open3"
require "json"

# Talks to Docker to manage Empire game containers.
#
# Each container is labeled with `empire.game_id` so the reconciler can find
# them. The container name is stored on the Game row.
#
# Uses the `docker` CLI rather than the Docker HTTP API, because the Docker
# socket is a Unix domain socket and Ruby's stdlib has no Net::HTTP::Unix.
# The CLI handles the socket natively.
#
# Development only, so far. Rails runs on the host there, so the `docker` on
# PATH is Rancher Desktop's and talks to the local daemon.
#
# Production is not wired: the image installs no `docker` CLI, and the web role
# mounts no Docker socket and sets no DOCKER_HOST. Every production game is
# still the hand-declared `empire-alpha` accessory in `config/deploy.yml`.
# Making this class work there needs the CLI in the Dockerfile plus a socket
# proxy allowing only the endpoints used here — never the raw socket, which is
# root on the host. See `working/ROADMAP.md` Phase S, unit S7.
#
# The class is deliberately thin: it creates, starts, stops, destroys, and
# lists containers. It never takes an image name, command, or bind mount from
# its caller — those come from the GameOptions rendering, so a compromised
# caller cannot escape the template.
class ContainerManager
  class Error < StandardError; end
  class NotFound < Error; end

  # The image every game container runs. In production this is the pinned
  # ghcr.io image. In development, falls back to the locally-built image.
  PRODUCTION_IMAGE = "ghcr.io/jamiemccarthy/empserver:sha-a3e71ab3ccc96f5556f9b86e98887d1200671481".freeze
  DEV_IMAGE = "empserver:4.4.1".freeze

  # Resource limits per container.
  MEMORY_LIMIT = "512m".freeze
  CPU_LIMIT = "1.0".freeze

  # The label every game container carries.
  GAME_LABEL = "empire.game_id".freeze

  # The prefix for container and volume names.
  NAME_PREFIX = "playempire-game".freeze

  def initialize(image: nil)
    @image = image || default_image
  end

  # Whether Docker is reachable. The reconciler uses this to skip silently
  # when Docker is not installed (e.g., in CI or on a fresh dev machine).
  def available?
    _, status = run_docker("info")
    status.success?
  rescue Error
    false
  end

  # The full container name for a game, using its numeric primary key:
  # playempire-game-<id>. Volumes use the same prefix:
  # playempire-game-<id>-data, playempire-game-<id>-backup.
  def self.container_name(game_id)
    "#{NAME_PREFIX}-#{game_id}"
  end

  # Create a container for a game. Returns the container id.
  # `env` is the hash from GameOptions#container_env.
  # `config_dir` is a directory containing rendered econfig, schedule, and
  # pre_update_hook files to mount read-only into the container.
  # `name` is the full container name (use ContainerManager.container_name).
  def create(game_id:, name:, env:, config_dir:, port: nil)
    args = %W[
      create
      --name #{name}
      --label #{GAME_LABEL}=#{game_id}
      --restart unless-stopped
      --memory #{MEMORY_LIMIT}
      --cpus #{CPU_LIMIT}
      -v #{config_dir}:/usr/local/etc/empire:ro
      -v #{name}-data:/usr/local/var/empire
      -v #{name}-backup:/backup
    ]

    env.each { |k, v| args << "-e" << "#{k}=#{v}" }
    args << "-p" << "#{port}:6665" if port

    args << @image

    output, status = run_docker(*args)
    raise Error, "Docker refused to create container: #{output}" unless status.success?

    # `docker create` prints the container id with a leading whitespace.
    output.strip
  end

  def start(container_id:)
    output, status = run_docker("start", container_id)
    raise Error, "Docker refused to start #{container_id}: #{output}" unless status.success?
  end

  def stop(container_id:)
    output, status = run_docker("stop", "-t", "30", container_id)
    raise NotFound, "Container #{container_id} not found" if output.include?("No such container")
    raise Error, "Docker refused to stop #{container_id}: #{output}" unless status.success?
  end

  def destroy(container_id:)
    output, status = run_docker("rm", "-f", "-v", container_id)
    raise NotFound, "Container #{container_id} not found" if output.include?("No such container")
    raise Error, "Docker refused to destroy #{container_id}: #{output}" unless status.success?
  end

  # List all containers labeled with empire.game_id. Returns an array of
  # hashes with :id, :labels, and :status.
  def list
    output, status = run_docker(
      "ps", "-a",
      "--filter", "label=#{GAME_LABEL}",
      "--format", "{{.ID}}\t{{.Label}}\t{{.Status}}"
    )
    return [] unless status.success?

    output.lines.map do |line|
      id, labels_raw, status_raw = line.chomp.split("\t", 3)
      labels = labels_raw.to_s.split(",").to_h { |pair| pair.split("=", 2) }
      {
        id: id,
        labels: labels,
        status: parse_status(status_raw)
      }
    end
  end

  # Inspect a single container, returning its full info.
  def inspect(container_id:)
    output, status = run_docker("inspect", container_id)
    raise NotFound, "Container #{container_id} not found" unless status.success?

    JSON.parse(output).first
  end

  # Return the container's log output (stdout + stderr combined).
  def logs(container_name:)
    output, _status = run_docker("logs", container_name)
    output
  rescue Error
    ""
  end

  # List archive files in a game's /backup volume by exec-ing into the
  # running container. Returns an array of {name:, timestamp:} hashes
  # sorted newest-first, or an empty array if the container is not running
  # or has no archives.
  #
  # Dev only: the production socket proxy (Phase S4) blocks EXEC, so this
  # returns [] in production. A production approach to archive monitoring
  # is separate (Phase AA5).
  def list_archives(container_name:)
    output, status = run_docker(
      "exec", container_name,
      "sh", "-c", "ls -t /backup/*.tar.gz 2>/dev/null"
    )
    return [] unless status.success?

    files = output.lines.map(&:chomp).reject(&:empty?)
    files.map do |path|
      name = File.basename(path)
      { name: name, timestamp: parse_archive_timestamp(name) }
    end
  rescue Error
    []
  end

  private

  def default_image
    Rails.env.production? ? PRODUCTION_IMAGE : DEV_IMAGE
  end

  def run_docker(*args)
    Open3.capture2e("docker", *args)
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
end
