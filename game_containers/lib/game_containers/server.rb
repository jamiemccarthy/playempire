require "digest"
require "json"
require "openssl"
require "rack/utils"

module GameContainers
  # The HTTP face of the game-containers service, which Rails calls through
  # ContainerManager. A plain Rack application that loads no Rails.
  #
  # Every request names a game by its id and carries only data: an
  # environment, config file contents, fairland's counts. Each is checked
  # here before GameContainers::Docker sees it, and Docker builds every
  # container's settings itself, so a caller holding the secret can manage
  # game containers and nothing else. It can't pick an image, mount, network
  # or capability, reach a container that isn't a game's, or read any
  # container's environment (D-20).
  class Server
    class Refused < StandardError; end

    GAME = %r{\A/games/(\d{1,9})(/.*)?\z}

    # The most a request body may hold: a game's config files are a few KB.
    MAX_BODY = 1_048_576
    MAX_FILES = 5
    MAX_FILE_SIZE = 65_536
    ENV_NAME = /\AEMPIRE_[A-Z_]{1,40}\z/
    ENV_VALUE = /\A[ -~]{0,200}\z/
    FILE_NAME = /\A[a-z_]{1,40}\z/
    SINCE = /\A[0-9A-Za-z:.\-]{1,40}\z/

    JSON_HEADERS = { "content-type" => "application/json" }.freeze

    def initialize(docker:, secret:, logger: nil)
      @docker = docker
      @secret = secret
      @logger = logger
    end

    def call(env)
      method = env["REQUEST_METHOD"]
      path = env["PATH_INFO"]

      # The health check carries no secret. It says only that the process is up.
      return text(200, "ok") if method == "GET" && path == "/up"
      return json(401, error: "unauthorised") unless authorised?(env["HTTP_AUTHORIZATION"])

      response = route(method, path, env)
      @logger&.info("#{method} #{path} #{response[0]}")
      response
    rescue Docker::NotFound => error
      json(404, error: error.message)
    rescue Refused => error
      json(422, error: error.message)
    rescue Docker::Error => error
      @logger&.warn("#{method} #{path}: #{error.message}")
      json(502, error: error.message)
    rescue JSON::ParserError
      json(400, error: "body is not JSON")
    end

    private

    def route(method, path, env)
      return json(200, available: @docker.available?) if method == "GET" && path == "/docker"
      return json(200, containers: @docker.list) if method == "GET" && path == "/containers"

      match = GAME.match(path) or return json(404, error: "no such route")
      game_id = Integer(match[1], 10)
      name = GameContainers.container_name(game_id)

      case [ method, match[2].to_s ]
      in [ "GET", "" ] then json(200, status: @docker.status_for(name))
      in [ "POST", "" ] then json(201, id: @docker.create(game_id: game_id, env: container_env(body(env))))
      in [ "DELETE", "" ] then (@docker.destroy(container_id: name); empty)
      in [ "POST", "/start" ] then (@docker.start(container_id: name); empty)
      in [ "POST", "/stop" ] then (@docker.stop(container_id: name); empty)
      in [ "DELETE", "/volumes" ] then (@docker.remove_volumes(name); empty)
      in [ "GET", "/logs" ] then text(200, @docker.logs(container_name: name, since: since(env)))
      in [ "GET", "/archives" ] then json(200, names: @docker.list_archives(container_name: name))
      in [ "GET", "/archives/newest" ] then newest_archive(name)
      in [ "PUT", "/config" ] then write_config(name, body(env))
      in [ "GET", %r{\A/config/} => sub ] then file_or_absent(@docker.read_config(name, file_name(sub.delete_prefix("/config/"))))
      in [ "GET", "/newcap_script" ] then file_or_absent(@docker.read_newcap_script(name))
      in [ "POST", "/world" ] then (@docker.create_world(name, fairland_args(body(env))); empty)
      else json(404, error: "no such route")
      end
    end

    def newest_archive(name)
      archive = @docker.read_newest_archive(container_name: name)
      return empty unless archive

      [ 200, { "content-type" => "application/octet-stream", "x-archive-name" => archive[:name] }, [ archive[:data] ] ]
    end

    def write_config(name, payload)
      files = payload["files"]
      executable = payload.fetch("executable", [])
      unless files.is_a?(Hash) && files.size.between?(1, MAX_FILES) && executable.is_a?(Array)
        raise Refused, "config needs 1 to #{MAX_FILES} files"
      end
      files.each do |file, content|
        file_name(file)
        raise Refused, "config file #{file} is not text of at most #{MAX_FILE_SIZE} bytes" unless content.is_a?(String) && content.bytesize <= MAX_FILE_SIZE
      end
      raise Refused, "an executable file isn't among the files" unless (executable - files.keys).empty?

      @docker.write_config(name, files, executable: executable)
      empty
    end

    # The container environment, which may set only EMPIRE_* variables, so
    # nothing like LD_PRELOAD can reach a game.
    def container_env(payload)
      env = payload["env"]
      raise Refused, "env must be an object" unless env.is_a?(Hash) && env.size <= 40

      env.each do |key, value|
        raise Refused, "env may set only EMPIRE_* variables, not #{key.to_s[0, 60].inspect}" unless key.match?(ENV_NAME)
        raise Refused, "env #{key} must be a short line of printable text" unless value.is_a?(String) && value.match?(ENV_VALUE)
      end
      env
    end

    def fairland_args(payload)
      args = payload["fairland_args"]
      unless args.is_a?(Array) && args.size == 4 && args.all? { |arg| arg.is_a?(String) && arg.match?(/\A\d{1,4}\z/) }
        raise Refused, "fairland_args must be four whole numbers"
      end
      args
    end

    def file_name(file)
      raise Refused, "file name #{file.to_s[0, 60].inspect} is not lowercase letters and underscores" unless file.to_s.match?(FILE_NAME)
      file
    end

    def since(env)
      value = Rack::Utils.parse_query(env["QUERY_STRING"].to_s)["since"]
      return nil if value.nil? || value.empty?
      raise Refused, "since is not a time" unless value.match?(SINCE)

      value
    end

    def body(env)
      raw = env["rack.input"].read(MAX_BODY + 1).to_s
      raise Refused, "body is over #{MAX_BODY} bytes" if raw.bytesize > MAX_BODY

      parsed = JSON.parse(raw.empty? ? "{}" : raw)
      raise Refused, "body must be a JSON object" unless parsed.is_a?(Hash)

      parsed
    end

    def file_or_absent(content)
      content.nil? ? json(404, error: "absent") : text(200, content)
    end

    def authorised?(header)
      provided = header.to_s.delete_prefix("Bearer ")
      return false if provided.empty? || @secret.to_s.empty?

      OpenSSL.fixed_length_secure_compare(Digest::SHA256.digest(provided), Digest::SHA256.digest(@secret))
    end

    def json(status, payload) = [ status, JSON_HEADERS, [ JSON.generate(payload) ] ]

    def text(status, body) = [ status, { "content-type" => "text/plain; charset=utf-8" }, [ body.to_s ] ]

    def empty = [ 204, {}, [] ]
  end
end
