require "digest"
require "json"
require "openssl"
require "time"

module Empire
  # The HTTP face the gateway turns towards Rails.
  #
  # A plain Rack application, so every hop is inspectable with curl and nothing
  # here needs the Rails application to be loaded. It speaks JSON in both
  # directions and holds no session state of its own — Empire::Registry does.
  class API
    SESSIONS = %r{\A/games/([^/]+)/sessions\z}
    SESSION  = %r{\A/games/([^/]+)/sessions/([^/]+)\z}
    INPUT    = %r{\A/games/([^/]+)/sessions/([^/]+)/input\z}
    COMMAND  = %r{\A/games/([^/]+)/sessions/([^/]+)/command\z}
    MAP      = %r{\A/games/([^/]+)/sessions/([^/]+)/map\z}
    NATION   = %r{\A/games/([^/]+)/sessions/([^/]+)/nation\z}
    DISTRIBUTION = %r{\A/games/([^/]+)/sessions/([^/]+)/distribution\z}
    NATIONS  = %r{\A/games/([^/]+)/sessions/([^/]+)/nations\z}
    RELATIONS = %r{\A/games/([^/]+)/sessions/([^/]+)/relations\z}
    OWN_RELATIONS = %r{\A/games/([^/]+)/sessions/([^/]+)/own-relations\z}
    NEWS     = %r{\A/games/([^/]+)/sessions/([^/]+)/news\z}
    WORLD    = %r{\A/games/([^/]+)/sessions/([^/]+)/world\z}

    JSON_HEADERS = { "content-type" => "application/json" }.freeze

    def initialize(registry:, secret:, logger: nil)
      @registry = registry
      @secret = secret
      @logger = logger
    end

    def call(env)
      method = env["REQUEST_METHOD"]
      path = env["PATH_INFO"]

      # The health check carries no secret, so a proxy can use it without one.
      # It reports only that the process is up.
      return text(200, "ok") if method == "GET" && path == "/up"
      return json(401, error: "unauthorised") unless authorised?(env["HTTP_AUTHORIZATION"])

      route(method, path, env)
    rescue UnknownSession => error
      json(404, error: error.message)
    rescue RefusedInput => error
      json(422, error: error.message)
    rescue LoginError => error
      json(502, error: error.message)
    rescue CommandTimeout => error
      json(504, error: error.message)
    # 423 rather than 504: nothing timed out and retrying changes nothing until
    # the player answers the question their own command asked.
    rescue AwaitingAnswer => error
      json(423, error: error.message)
    rescue SanctuaryBlocked
      json(409, error: "This country has not broken sanctuary yet.")
    rescue JSON::ParserError
      json(400, error: "body is not JSON")
    end

    private

    def route(method, path, env)
      if method == "GET" && (match = SESSIONS.match(path))
        list_sessions(match[1])
      elsif method == "POST" && (match = SESSIONS.match(path))
        open_session(match[1], body(env))
      elsif method == "POST" && (match = INPUT.match(path))
        send_input(match[2], body(env))
      elsif method == "POST" && (match = COMMAND.match(path))
        run_command(match[2], body(env))
      elsif method == "GET" && (match = MAP.match(path))
        sector_map(match[2])
      elsif method == "GET" && (match = NATION.match(path))
        nation(match[2])
      elsif method == "GET" && (match = DISTRIBUTION.match(path))
        distribution(match[2])
      elsif method == "GET" && (match = NATIONS.match(path))
        nations(match[2])
      elsif method == "GET" && (match = RELATIONS.match(path))
        relations(match[2])
      elsif method == "GET" && (match = OWN_RELATIONS.match(path))
        own_relations(match[2])
      elsif method == "GET" && (match = NEWS.match(path))
        news(match[2])
      elsif method == "GET" && (match = WORLD.match(path))
        world(match[2])
      elsif method == "DELETE" && (match = SESSION.match(path))
        close_session(match[2])
      else
        json(404, error: "no such endpoint")
      end
    end

    def list_sessions(game)
      sessions = @registry.entries.select { |entry| entry.game == game }
      json(200, sessions: sessions.map { |entry| describe(entry) })
    end

    def open_session(game, params)
      country = params["country"]
      password = params["password"]
      return json(400, error: "country and password are required") if country.nil? || password.nil?

      journal_after = params["journal_after"]
      return json(400, error: "journal_after must be a whole number") unless journal_after.nil? || journal_after.is_a?(Integer)

      entry = @registry.open(
        game: game,
        country: country,
        password: password,
        deity: params.fetch("deity", false),
        journal_after: journal_after
      )
      json(201, session: describe(entry))
    end

    def send_input(id, params)
      line = params["line"]
      return json(400, error: "line is required") if line.nil?

      expect = params["expect"]
      return json(400, error: "expect must be an object") unless expect.nil? || expect.is_a?(Hash)

      @registry.send_line(id, line, expect: expect)
      json(202, accepted: true)
    end

    # The synchronous half of the input API: send one line, wait for the reply.
    # `discarded` names why output was withheld when it was — the caller gets
    # to know the command ran without being handed what it printed.
    def run_command(id, params)
      line = params["line"]
      return json(400, error: "line is required") if line.nil?

      timeout = params.fetch("timeout", 30).to_f
      batch = @registry.run(id, line, timeout: timeout)
      json(200, batch: batch)
    end

    # The player's own three-tier sector map, composited live. See
    # SectorMapView for what it takes to gather and why a sanctuary country
    # gets a distinct 409 rather than a raw parser error.
    def sector_map(id)
      cells = SectorMapView.fetch(@registry.find(id).session)
      json(200, cells: cells)
    end

    # The player's own nation summary and unit roster, live. See NationView
    # for what it takes to gather and why the tech-gated unit-type tables
    # need no ownership filtering of their own.
    def nation(id)
      json(200, **NationView.fetch(@registry.find(id).session))
    end

    # The player's distribution routes, live. See DistributionView.
    def distribution(id)
      json(200, routes: DistributionView.fetch(@registry.find(id).session))
    end

    # All nations from a deity session. The decoder strips the passwd field
    # before the records leave the gateway, so the password never reaches
    # Rails. Returns 403 if the session is not a deity session.
    def nations(id)
      entry = @registry.find(id)
      return json(403, error: "nations requires a deity session") unless entry.deity?

      session = entry.session
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      decoder = Xdump::Decoder.new(catalog)
      records = Xdump.decode(decoder, session, "nat")

      json(200, nations: records)
    end

    # All diplomatic relations from a deity session, decoded with the shared
    # xdump decoder. Relations are read live each call so a `declare` change
    # reaches the next allies-broadcast immediately. Returns 403 if the
    # session is not a deity session.
    def relations(id)
      entry = @registry.find(id)
      return json(403, error: "relations requires a deity session") unless entry.deity?

      json(200, relations: Empire::RelationsView.fetch(entry.session))
    end

    # The relations table as the session's own country may read it, with
    # Empire's masking applied. Any session may call it; it is the player read,
    # where /relations is the deity-only read. See PlayerRelationsView.
    def own_relations(id)
      json(200, relations: Empire::PlayerRelationsView.fetch(@registry.find(id).session))
    end

    # The world's news with each item's headline wording, from the player's own
    # session. See NewsView for why it is never a deity's.
    def news(id)
      json(200, news: NewsView.fetch(@registry.find(id).session))
    end

    # All world tables from a deity session, for snapshot capture. Decodes each
    # of the world-state tables (sect, nat, ship, plane, land, nuke) with the
    # shared xdump decoder, which strips the passwd field from nat records
    # before they leave the gateway. Returns 403 if the session is not a deity
    # session.
    WORLD_TABLES = %w[sect nat ship plane land nuke].freeze

    def world(id)
      entry = @registry.find(id)
      return json(403, error: "world requires a deity session") unless entry.deity?

      session = entry.session
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      decoder = Xdump::Decoder.new(catalog)

      tables = {}
      WORLD_TABLES.each do |table|
        tables[table] = Xdump.decode(decoder, session, table)
      end

      json(200, tables: tables)
    end

    def close_session(id)
      @registry.close(id)
      [ 204, {}, [] ]
    end

    # Never includes the password, which the registry does not keep either.
    def describe(entry)
      {
        id: entry.id,
        game: entry.game,
        country: entry.country,
        deity: entry.deity?,
        phase: entry.session.phase,
        awaiting: entry.session.awaiting,
        # Set only at an argument prompt, so a page reloaded mid-question can
        # show the question again and say which command asked it.
        question: entry.session.question,
        command: entry.session.running_command,
        # BTUs left at the last command prompt, so a page loaded between
        # commands can show them; nil before the first one.
        btus: entry.session.prompt&.btus,
        opened_at: entry.opened_at.utc.iso8601
      }
    end

    def body(env)
      raw = env["rack.input"]&.read.to_s
      return {} if raw.empty?

      parsed = JSON.parse(raw)
      parsed.is_a?(Hash) ? parsed : {}
    end

    # Both sides hold the same secret. Hashing first makes the comparison
    # constant-time regardless of how long the supplied value is.
    def authorised?(header)
      provided = header.to_s.delete_prefix("Bearer ")
      return false if provided.empty? || @secret.to_s.empty?

      OpenSSL.fixed_length_secure_compare(
        Digest::SHA256.digest(provided),
        Digest::SHA256.digest(@secret)
      )
    end

    def json(status, payload)
      [ status, JSON_HEADERS.dup, [ JSON.generate(payload) ] ]
    end

    def text(status, message)
      [ status, { "content-type" => "text/plain" }, [ message ] ]
    end
  end
end
