require "net/http"
require "json"
require Rails.root.join("game_containers/lib/game_containers/naming").to_s

# Rails's way to manage game containers: a client for the game-containers
# service (bin/game-containers), the one process with the Docker socket.
# Rails itself has no Docker access at all (D-20).
#
# Each method asks the service to do one thing to one game, named by its
# container name (playempire-game-<id>), and the service decides every
# container's settings. A name that isn't a game container's is refused here,
# before any request.
#
# GAME_CONTAINERS_URL says where the service is and GAME_CONTAINERS_SECRET is
# the bearer token both sides hold. With no URL (the test environment),
# `available?` is false and every other call raises Error.
class ContainerManager
  class Error < StandardError; end
  class NotFound < Error; end

  # [T] How long the service may take to say whether Docker is reachable
  # before it counts as unreachable, so a hung service can't hang a job or
  # a page.
  AVAILABILITY_TIMEOUT = 3

  OPEN_TIMEOUT = 3
  # Building a world or reading a large archive takes a few seconds.
  READ_TIMEOUT = 120
  # [T] Listing containers is one `docker ps`; the admin dashboard waits on it.
  LIST_TIMEOUT = 10

  def self.container_name(game_id) = GameContainers.container_name(game_id)

  def self.endpoint_for(game_id) = GameContainers.endpoint_for(game_id)

  def initialize(url: ENV["GAME_CONTAINERS_URL"], secret: ENV["GAME_CONTAINERS_SECRET"])
    @url = url.to_s
    @secret = secret.to_s
  end

  # Whether game containers can be managed: :available,
  # :service_unreachable (no service configured, or it doesn't answer within
  # AVAILABILITY_TIMEOUT), or :docker_unreachable (the service answers but
  # Docker doesn't answer it).
  def availability
    return :service_unreachable if @url.empty?

    response = request(Net::HTTP::Get, "/docker", read_timeout: AVAILABILITY_TIMEOUT, open_timeout: AVAILABILITY_TIMEOUT)
    return :service_unreachable unless response.code == "200"

    JSON.parse(response.body)["available"] == true ? :available : :docker_unreachable
  rescue Error, JSON::ParserError
    :service_unreachable
  end

  def available? = availability == :available

  # Creates a game's container from the service's fixed template. Returns the
  # container id. `env` is GameOptions#container_env.
  def create(game_id:, env:)
    body(call(Net::HTTP::Post, "/games/#{Integer(game_id)}", { env: env }))["id"]
  end

  def start(container_id:) = call(Net::HTTP::Post, "#{game_path(container_id)}/start")

  def stop(container_id:) = call(Net::HTTP::Post, "#{game_path(container_id)}/stop")

  # Removes the container. Its named volumes go separately, in remove_volumes.
  def destroy(container_id:) = call(Net::HTTP::Delete, game_path(container_id))

  # Removes the game's data, backup and config volumes.
  def remove_volumes(container_name) = call(Net::HTTP::Delete, "#{game_path(container_name)}/volumes")

  # Every container labeled empire.game_id, as hashes with :id, :name,
  # :labels and :status ("running", "restarting" or "exited").
  def list
    body(call(Net::HTTP::Get, "/containers", read_timeout: LIST_TIMEOUT))["containers"].map do |container|
      container.transform_keys(&:to_sym)
    end
  end

  # The Docker status of a game's container ("running", "exited", ...), or
  # nil when it has none.
  def status_for(container_name)
    body(call(Net::HTTP::Get, game_path(container_name)))["status"]
  end

  # The container's log output; `since:` limits it to recent output, as a
  # time ("2026-10-18T14:00:00") or a duration ("20m"). Empty when it can't
  # be read.
  def logs(container_name:, since: nil)
    query = since ? "?#{URI.encode_www_form(since: since)}" : ""
    call(Net::HTTP::Get, "#{game_path(container_name)}/logs#{query}").body.to_s
  rescue Error
    ""
  end

  # The archives in a game's backup volume, newest first, as hashes with
  # :name, :timestamp and :game_id.
  def list_archives(container_name:)
    game_id = GameContainers.game_id_from(container_name)
    body(call(Net::HTTP::Get, "#{game_path(container_name)}/archives"))["names"].map do |name|
      { name: name, timestamp: Time.parse(name.delete_suffix(".tar.gz")), game_id: game_id }
    end
  end

  # The newest archive in a game's backup volume, as { name:, data: }, or nil
  # when there is none.
  def read_newest_archive(container_name:)
    response = call(Net::HTTP::Get, "#{game_path(container_name)}/archives/newest")
    return nil if response.code == "204"

    { name: response["x-archive-name"], data: response.body.b }
  end

  # Writes files onto a game's config volume; names in `executable` get mode
  # 0755, the rest 0644.
  def write_config(container_name, files, executable: [])
    call(Net::HTTP::Put, "#{game_path(container_name)}/config", { files: files, executable: executable })
  end

  # One config file's contents, or nil when the volume doesn't have it.
  def read_config(container_name, file)
    raise Error, "Refusing to read config file #{file.inspect}" unless file.to_s.match?(/\A[a-z_]+\z/)

    file_or_nil("#{game_path(container_name)}/config/#{file}")
  end

  # fairland's newcap_script from the game's data volume, or nil before
  # create_world has written it.
  def read_newcap_script(container_name) = file_or_nil("#{game_path(container_name)}/newcap_script")

  # Builds a new world in the game's data volume (`files -f`, then fairland
  # with `fairland_args`). Only for a data volume with no newcap_script:
  # `files -f` starts the world over.
  def create_world(container_name, fairland_args)
    call(Net::HTTP::Post, "#{game_path(container_name)}/world", { fairland_args: fairland_args.map(&:to_s) })
  end

  private

  def game_path(container_name)
    game_id = GameContainers.game_id_from(container_name)
    raise Error, "Refusing #{container_name.inspect}: not an app-created game container" unless game_id

    "/games/#{game_id}"
  end

  def file_or_nil(path)
    call(Net::HTTP::Get, path).body.to_s.force_encoding(Encoding::UTF_8)
  rescue NotFound
    nil
  end

  # Sends the request and returns the response, raising NotFound for a 404
  # and Error, with the service's message, for anything else that isn't 2xx.
  def call(type, path, payload = nil, read_timeout: READ_TIMEOUT)
    response = request(type, path, payload, read_timeout: read_timeout)
    case response.code.to_i
    when 200..299 then response
    when 404 then raise NotFound, message(response)
    else raise Error, "game-containers #{response.code}: #{message(response)}"
    end
  end

  def request(type, path, payload = nil, read_timeout: READ_TIMEOUT, open_timeout: OPEN_TIMEOUT)
    raise Error, "GAME_CONTAINERS_URL is not set" if @url.empty?

    uri = URI.join(@url, path)
    message = type.new(uri)
    message["Authorization"] = "Bearer #{@secret}"
    if payload
      message["Content-Type"] = "application/json"
      message.body = JSON.generate(payload)
    end

    http = Net::HTTP.new(uri.host, uri.port)
    http.open_timeout = open_timeout
    http.read_timeout = read_timeout
    http.request(message)
  rescue ::Timeout::Error, IOError, SystemCallError, Net::HTTPBadResponse => e
    raise Error, "game-containers unreachable: #{e.class}: #{e.message}"
  end

  def body(response) = JSON.parse(response.body)

  def message(response)
    JSON.parse(response.body.to_s)["error"]
  rescue JSON::ParserError
    response.body.to_s[0, 300]
  end
end
