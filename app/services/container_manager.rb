require "net/http"
require "json"

# Talks to the Docker API to manage Empire game containers.
#
# Each container is labeled with `empire.game_id` so the reconciler can find
# them. The container name is stored on the Game row.
#
# In production, this goes through a Docker socket proxy (Phase S4) that
# allows only the endpoints this class uses. In development, it is typically
# not configured — games are managed by hand through Kamal accessories.
#
# The class is deliberately thin: it creates, starts, stops, destroys, and
# lists containers. It never takes an image name, command, or bind mount from
# its caller — those come from the GameOptions rendering, so a compromised
# caller cannot escape the template.
class ContainerManager
  class Error < StandardError; end
  class NotFound < Error; end

  # The image every game container runs. Pinned, not caller-supplied.
  IMAGE = "ghcr.io/jamiemccarthy/empserver:sha-a3e71ab3ccc96f5556f9b86e98887d1200671481".freeze

  # Resource limits per container.
  MEMORY_LIMIT = "512m".freeze
  CPU_LIMIT = "1.0".freeze

  # The label every game container carries.
  GAME_LABEL = "empire.game_id".freeze

  attr_reader :url

  def initialize(url:)
    @url = url
  end

  # Create a container for a game. Returns the container id.
  # `env` is the hash from GameOptions#container_env.
  def create(game_id:, name:, env:)
    body = {
      Image: IMAGE,
      Hostname: name,
      name: name,
      Labels: { GAME_LABEL => game_id.to_s },
      Env: env.map { |k, v| "#{k}=#{v}" },
      HostConfig: {
        RestartPolicy: { Name: "unless-stopped" },
        Memory: parse_memory(MEMORY_LIMIT),
        NanoCpus: parse_cpus(CPU_LIMIT)
      }
    }

    response = post("/containers/create?name=#{name}", body)
    raise Error, "Docker refused to create container: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)["Id"]
  end

  def start(container_id:)
    response = post("/containers/#{container_id}/start", nil)
    raise Error, "Docker refused to start #{container_id}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)
  end

  def stop(container_id:)
    response = post("/containers/#{container_id}/stop?t=30", nil)
    raise NotFound, "Container #{container_id} not found" if response.code == "404"
    raise Error, "Docker refused to stop #{container_id}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)
  end

  def destroy(container_id:)
    response = delete("/containers/#{container_id}?force=true&v=true")
    raise NotFound, "Container #{container_id} not found" if response.code == "404"
    raise Error, "Docker refused to destroy #{container_id}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)
  end

  # List all containers labeled with empire.game_id. Returns an array of
  # hashes with :id, :labels, and :status.
  def list
    response = get("/containers/json?all=true&filters=#{URI.encode_www_form_component({ label: [ GAME_LABEL ] }.to_json)}")
    return [] unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body).map do |container|
      {
        id: container["Id"],
        labels: container["Labels"] || {},
        status: container["State"]
      }
    end
  rescue JSON::ParserError
    []
  end

  private

  def get(path)
    request(Net::HTTP::Get, path)
  end

  def post(path, body)
    request(Net::HTTP::Post, path, body)
  end

  def delete(path)
    request(Net::HTTP::Delete, path)
  end

  def request(type, path, body = nil)
    uri = URI.join(@url, path)
    http = Net::HTTP.new(uri.host, uri.port)
    http.read_timeout = 30
    req = type.new(uri)
    req["Content-Type"] = "application/json"
    req.body = JSON.generate(body) if body
    http.request(req)
  rescue Errno::ECONNREFUSED, Errno::ENOENT
    raise Error, "Docker API at #{@url} is not reachable"
  end

  def parse_memory(spec)
    # "512m" → 512 * 1024 * 1024
    case spec
    when /(\d+)m\z/ then Integer($1) * 1024 * 1024
    when /(\d+)g\z/ then Integer($1) * 1024 * 1024 * 1024
    else Integer(spec)
    end
  end

  def parse_cpus(spec)
    # "1.0" → 1_000_000_000 nanocpus
    (Float(spec) * 1_000_000_000).to_i
  end
end
