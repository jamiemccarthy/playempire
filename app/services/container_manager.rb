require "open3"
require "json"

# Talks to Docker to manage Empire game containers.
#
# Each container is labeled with `empire.game_id` so the reconciler can find
# them. The container name is stored on the Game row.
#
# Uses the `docker` CLI rather than the Docker HTTP API, because the Docker
# socket is a Unix domain socket and Ruby's stdlib has no Net::HTTP::Unix.
# The CLI handles the socket natively and is already installed everywhere
# this app runs.
#
# In production, the `docker` CLI inside the container talks to a Docker
# socket proxy (Phase S4) that allows only the endpoints this class uses.
# In development, it talks to the local Docker daemon directly.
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

  # The files every container needs mounted. These are rendered from
  # GameOptions and the existing config/empire templates.
  CONFIG_FILES = %w[econfig schedule pre_update_hook].freeze

  def initialize(image: nil)
    @image = image || default_image
  end

  # Create a container for a game. Returns the container id.
  # `env` is the hash from GameOptions#container_env.
  # `config_dir` is a directory containing rendered econfig, schedule, and
  # pre_update_hook files to mount read-only into the container.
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
end
