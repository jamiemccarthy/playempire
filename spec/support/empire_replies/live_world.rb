require "socket"
require "puma"
require "puma/configuration"
require Rails.root.join("gateway/lib/empire").to_s
require Rails.root.join("game_containers/lib/game_containers").to_s

module EmpireReplies
  # A throwaway game for recording: a real Empire container built the way
  # GameProvisioner builds one, and the real gateway code (Empire::Registry
  # behind Empire::API) serving HTTP on a free local port, both inside the
  # spec process. Loaded only while recording.
  #
  # One world serves the whole run and is removed when the process exits, so
  # countries a spec creates are still there for the next spec. A recording
  # that cares about what came before should set that up in its own block.
  # A recording that asks for other options (`world: { uses_food: false }`)
  # gets a second world built with them, shared the same way.
  #
  # Needs Docker and the development images GameContainers::Docker::DEV_IMAGE
  # and DEV_TOOLS_IMAGE (built from the empserver-docker repo).
  class LiveWorld
    # Game ids from here up are never a real development game's, so the
    # container's name and port can't collide with one.
    GAME_ID_BASE = 9900

    # Long enough that no update runs while recording unless a spec forces
    # one (the deity's `force` command).
    UPDATE_MINUTES = 600

    SECRET = "empire-replies-recording".freeze

    # Bigger than a default game, so each example can have a country of its
    # own and recordings don't depend on what ran before them. Uses food
    # (Empire's NOFOOD 0), so a recording can show starvation. A recording's
    # `world:` options are merged over these.
    WORLD = { world_x: 128, world_y: 64, num_countries: 30, uses_food: true }.freeze

    # The game name the world's own setup sessions use. The gateway keys
    # sessions by game and country, so these never share one with a spec, and
    # their output is left out of recordings.
    SETUP_GAME = "recording-setup".freeze

    GATEWAY_SETTINGS = %w[EMPIRE_GATEWAY_URL EMPIRE_GATEWAY_SECRET].freeze

    # The world for these options (merged over WORLD), built on first use.
    def self.instance(options = {})
      @instances ||= {}
      @instances[options] ||= new(options, taken: @instances.values.map(&:game_id)).tap do |world|
        world.boot
        at_exit { world.shut_down }
      end
    end

    attr_reader :game_id

    def initialize(options = {}, taken: [])
      @options = WORLD.merge(options)
      @docker = GameContainers::Docker.new
      @game_id = (GAME_ID_BASE...(GAME_ID_BASE + 100)).to_a.excluding(taken).sample
      @countries = {}
      @numbers = {}
      @capitals_by_name = {}
      @posts = []
      @posts_lock = Mutex.new
      @original_settings = ENV.to_h.slice(*GATEWAY_SETTINGS)
      @pointed = 0
      # The world's own setup goes straight to the gateway, past any stub a
      # recording has put on EmpireGateway, so it never lands in the file.
      @gateway = METHODS.to_h { |method| [ method, EmpireGateway.method(method) ] }
    end

    def image = @docker.instance_variable_get(:@image)

    def boot
      raise "Docker isn't running, so nothing can be recorded" unless @docker.available?

      options = GameOptions.new(name: "recording", update_minutes: UPDATE_MINUTES, **@options)
      @docker.write_config(container_name, {
        "econfig" => options.econfig_content,
        "ship_types" => options.ship_types_content,
        "schedule" => ScheduleRenderer.new(options, anchor: Time.current).render
      })
      @docker.create_world(container_name, options.fairland_args)
      @capitals = CapitalPlan.parse(@docker.read_newcap_script(container_name))
      @docker.create(game_id: @game_id, env: options.container_env)
      @docker.start(container_id: container_name)
      @empire_host, @empire_port = GameContainers.endpoint_for(@game_id)
      wait_for_empire
      start_gateway
    end

    def shut_down
      @server&.stop(true)
      @registry&.close_all
      @docker.destroy(container_id: container_name)
      @docker.remove_volumes(container_name)
    rescue GameContainers::Docker::Error => error
      warn "EmpireReplies: couldn't remove #{container_name}: #{error.message}"
    end

    # The country number this world gave a country of this name, adding the
    # country first if this world doesn't have it yet.
    def number(name)
      ensure_country(name)
      @numbers.fetch(name)
    end

    # Where the country's capital is, as the deity's absolute "x,y" (a
    # country's own coordinates are relative to it, so it is 0,0 to them).
    # Adds the country first if this world doesn't have it yet. For deity
    # setup lines that act on the country's land, such as `build`.
    def capital(name)
      ensure_country(name)
      @capitals_by_name.fetch(name)
    end

    # Tells this world that the spec is about to rename a country, so a
    # session opened under the new name logs in as that country rather than
    # adding a new one. Adds the country first if this world doesn't have it.
    def also_known_as(new_name, old_name)
      @countries[new_name] = ensure_country(old_name)
      @numbers[new_name] = @numbers.fetch(old_name)
      @capitals_by_name[new_name] = @capitals_by_name.fetch(old_name)
    end

    # Runs lines as the deity, outside any recording.
    def deity(*lines)
      with_rails_pointed_here { run_as(Game::DEITY_NAME, Game::DEITY_STARTING_PASSWORD, lines, deity: true) }
    end

    # Runs lines as a country, creating it first if this world doesn't have
    # it yet, outside any recording.
    def country(name, *lines)
      with_rails_pointed_here { run_as(name, ensure_country(name), lines) }
    end

    # The arguments a recorded call is really sent with: the passwords this
    # world gave its deity and countries, in place of the spec's own.
    def real_arguments(method, arguments)
      return arguments unless method == :open_session

      password = arguments[:deity] ? Game::DEITY_STARTING_PASSWORD : ensure_country(arguments.fetch(:country))
      arguments.merge(password: password)
    end

    # What the gateway posted since the last call, and forgets it.
    def take_posts
      @posts_lock.synchronize { @posts.dup.tap { @posts.clear } }
    end

    def add_post(post)
      @posts_lock.synchronize { @posts << post }
    end

    # Waits until the spec's session for this country is at a prompt again.
    # The session sets what it is waiting for and posts the batch under one
    # lock, so once a prompt shows here the post has been made.
    def wait_for_prompt(game:, country:, timeout: 15)
      deadline = Time.current + timeout
      loop do
        entry = @registry.entries.find { |each| each.game == game && each.country == country && !each.deity? }
        return if entry && entry.session.awaiting

        raise "#{country}'s session wasn't back at a prompt within #{timeout}s" if Time.current > deadline

        sleep 0.05
      end
    end

    # EmpireGateway reads where the gateway is from ENV on every call. Calls
    # nest (a recording adds a country partway through), so the settings go
    # back only when the outermost one ends.
    def point_rails_at_gateway
      @pointed += 1
      ENV["EMPIRE_GATEWAY_URL"] = "http://127.0.0.1:#{@gateway_port}"
      ENV["EMPIRE_GATEWAY_SECRET"] = SECRET
    end

    def restore_rails_settings
      @pointed -= 1
      return if @pointed.positive?

      GATEWAY_SETTINGS.each { |name| ENV[name] = @original_settings[name] }
    end

    def close_sessions = @registry.close_all

    # Stands in for Empire::RailsClient: answers the gateway's endpoint
    # lookups with this world's container, and keeps the output the gateway
    # posts so a recording can include it.
    class RailsStandIn
      def initialize(world) = @world = world

      # Shaped as Empire::RailsClient#post_output posts it.
      def post_output(game:, country:, session_id:, payload:)
        unless game == SETUP_GAME
          output = JSON.parse(JSON.generate(payload.merge(session_id: session_id)))
          @world.add_post("game" => game, "country" => country, "output" => output)
        end
        true
      end
    end

    private

    def container_name = GameContainers.container_name(@game_id)

    def wait_for_empire
      deadline = Time.current + 60
      begin
        TCPSocket.new(@empire_host, @empire_port).close
      rescue SystemCallError
        raise "#{container_name} never accepted connections" if Time.current > deadline

        sleep 0.5
        retry
      end
    end

    def start_gateway
      host = @empire_host
      port = @empire_port
      rails = RailsStandIn.new(self)
      @registry = Empire::Registry.new(
        connect: ->(_game) { Empire::Connection.new(host: host, port: port) },
        handler_for: ->(entry) { Empire::OutputHandler.for(entry: entry, client: rails) },
        interceptions: Empire::Interceptions::DEFAULT,
        silences: Empire::Interceptions::SILENCES
      )
      @gateway_port = free_port
      @server = Puma::Server.new(Empire::API.new(registry: @registry, secret: SECRET), nil,
                                 min_threads: 1, max_threads: 8, log_writer: Puma::LogWriter.null)
      @server.add_tcp_listener("127.0.0.1", @gateway_port)
      @server.run
    end

    def free_port
      server = TCPServer.new("127.0.0.1", 0)
      server.addr[1]
    ensure
      server&.close
    end

    def with_rails_pointed_here
      point_rails_at_gateway
      yield
    ensure
      restore_rails_settings
    end

    def run_as(name, password, lines, deity: false)
      session = @gateway[:open_session].call(game: SETUP_GAME, country: name, password: password, deity: deity)
      lines.map { |line| @gateway[:run_command].call(game: SETUP_GAME, session_id: session.fetch("id"), line: line) }
    ensure
      @gateway[:close_session].call(game: SETUP_GAME, session_id: session.fetch("id")) if session
    end

    # The password for a country of this name, adding it on the next unused
    # capital if this world doesn't have it yet.
    def ensure_country(name)
      @countries[name] ||= begin
        capital = @capitals[@countries.size] or raise "this world has no capital left for #{name}"
        @numbers[name] = capital.number
        @capitals_by_name[name] = "#{capital.x},#{capital.y}"
        password = SecureRandom.alphanumeric(12)
        quoted = name.include?(" ") ? %("#{name}") : name
        deity("add #{capital.number} #{quoted} #{password} p", "newcap #{capital.number} #{capital.x},#{capital.y}")
        password
      end
    end
  end
end
