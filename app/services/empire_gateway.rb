require "net/http"
require "uri"

# Talks to the gateway process, which is the only thing in this system that
# speaks Empire's line protocol.
#
# Everything here is a short server-to-server call over the private network.
# Nothing in a request path waits on Empire itself: opening a session is the
# one call that does real work, and it takes as long as four lines of
# handshake.
class EmpireGateway
  class Error < StandardError; end

  # The gateway is not answering. Usually it is restarting.
  class Unavailable < Error; end

  # The gateway holds no such session. It restarted, or the session was closed.
  class UnknownSession < Error; end

  # The gateway will not send that line. The message says why, and is written
  # for a player to read.
  class Refused < Error; end

  # A synchronous command was sent and the reply never came. Named to stay
  # clear of ::Timeout, which is rescued below.
  class ReplyTimeout < Error; end

  # The session is at an argument prompt: a command the player is already
  # running has asked them a question. Reading the map or the nation needs a
  # command prompt, so neither can be read until they answer.
  class AwaitingAnswer < Error; end

  # Every pane-read slot on this web process is taken (GatewayReadSlots), so
  # the read wasn't tried. Raised in Rails, never by the gateway.
  class Busy < Error; end

  # The session's country has not run `break` yet. `xdump sect`, `map` and
  # `bmap` all refuse a sanctuary country, so there is no map to show.
  class SanctuaryBlocked < Error; end

  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 10

  # Setting a game up runs dozens of commands one after another, so its calls
  # get their own, longer allowance. Nothing a player does uses this.
  SETUP_READ_TIMEOUT = 60

  # The sector map and nation summary each cost several sequential
  # session.run calls on the gateway side (one per xdump table, plus map or
  # the unit rosters), and the gateway now waits its turn on a busy session
  # rather than failing instantly, so one contended call can cost a few real
  # seconds. READ_TIMEOUT alone is too tight for that to fit.
  VIEW_READ_TIMEOUT = 25

  # A world snapshot runs xdump for six tables plus catalog bootstrapping —
  # roughly sixteen sequential commands on the deity session. With contention
  # from the status refresher (which shares the same deity session), each
  # command may wait its turn, so the whole capture can take 20-30 seconds.
  SNAPSHOT_READ_TIMEOUT = 60

  # The health check answers at once when the gateway is up.
  UP_READ_TIMEOUT = 2

  class << self
    # Whether the gateway process answers its health check (`GET /up`, which
    # needs no secret). Quick to fail, for the admin dashboard.
    def up?
      uri = URI.join(base_url, "/up")
      send_request(uri, Net::HTTP::Get.new(uri), UP_READ_TIMEOUT).code == "200"
    rescue Unavailable
      false
    end

    # `journal_after`, the highest command journal sequence stored for the
    # country, keeps the gateway numbering new journal records after it, even
    # once a restart has reset its count (Empire::Session#continue_journal_after).
    def open_session(game:, country:, password:, deity: false, journal_after: nil)
      request = { country: country, password: password, deity: deity }
      request[:journal_after] = journal_after if journal_after
      body = post("/games/#{escape(game)}/sessions", request)
      body.fetch("session")
    end

    # `expect` names the prompt the line was checked against (see
    # Empire::Session#send_line); the gateway refuses the line if the server
    # has moved on to a different one.
    def send_line(game:, session_id:, line:, expect: nil)
      body = { line: line }
      body[:expect] = expect if expect
      post("/games/#{escape(game)}/sessions/#{escape(session_id)}/input", body)
      true
    end

    # Send one line and wait for what it printed, rather than letting the
    # output arrive later through the callback. For setup and administration,
    # where a program is reading the answer and no player is watching.
    #
    # The reply is {"lines" =>, "prompt" =>, "discarded" =>}. A non-null
    # `discarded` means the gateway threw the output away and says why —
    # a country `edit` prints the Empire password, so its output never leaves
    # the gateway.
    def run_command(game:, session_id:, line:, timeout: 30)
      body = post("/games/#{escape(game)}/sessions/#{escape(session_id)}/command",
                  { line: line, timeout: timeout }, read_timeout: SETUP_READ_TIMEOUT)
      body.fetch("batch")
    end

    # The session's three-tier sector map, composited live by the gateway.
    # Returns an array of {"x", "y", "char", "tier", "sect"}.
    def sector_map(game:, session_id:)
      get("/games/#{escape(game)}/sessions/#{escape(session_id)}/map", read_timeout: VIEW_READ_TIMEOUT)
        .fetch("cells")
    end

    # The session's nation summary and unit roster, live. Returns
    # {"country" => {...}, "ships" => [...], "planes" => [...],
    # "land" => [...], "nukes" => [...]}.
    def nation(game:, session_id:)
      get("/games/#{escape(game)}/sessions/#{escape(session_id)}/nation", read_timeout: VIEW_READ_TIMEOUT)
    end

    # The session's distribution routes, live: for each of the player's
    # sectors with a distribution center elsewhere, Empire's `bestpath` to it.
    # Returns an array of {"x", "y", "dist_x", "dist_y", "path"}, where
    # `path` is the direction letters ending in "h", or nil for no route.
    def distribution(game:, session_id:)
      get("/games/#{escape(game)}/sessions/#{escape(session_id)}/distribution", read_timeout: VIEW_READ_TIMEOUT)
        .fetch("routes")
    end

    # The world's news from the session's own `xdump news`, each item with its
    # headline wording. Returns an array of {"actor", "action", "victim",
    # "times", "duration", "time", "story" => [wording, wording]}, where the
    # country fields are Empire country numbers and `time` is epoch seconds.
    def news(game:, session_id:)
      get("/games/#{escape(game)}/sessions/#{escape(session_id)}/news", read_timeout: VIEW_READ_TIMEOUT)
        .fetch("news")
    end

    # All nations from a deity session, decoded by the gateway with the
    # passwd field stripped. Returns {"nations" => [{:cnum, :stat, ...}, ...]}.
    def nations(game:, session_id:)
      get("/games/#{escape(game)}/sessions/#{escape(session_id)}/nations", read_timeout: VIEW_READ_TIMEOUT)
    end

    # Diplomatic relations from a deity session, decoded by the gateway and
    # read live each call so a `declare` change reaches the next allies
    # broadcast immediately. Returns {"relations" =>
    # [{:uid, :timestamp, :relations => ["allied", ...]}, ...]}. Used by
    # RelationsRead to resolve who an allies message reaches.
    def relations(game:, session_id:)
      get("/games/#{escape(game)}/sessions/#{escape(session_id)}/relations", read_timeout: VIEW_READ_TIMEOUT)
        .fetch("relations")
    end

    # Relations as the session's own country may read them (`xdump relat` with
    # Empire's masking; "unknown" where the country has no contact). Same shape
    # as #relations, but from a player session: the gateway's /relations
    # endpoint refuses anything but a deity.
    def own_relations(game:, session_id:)
      get("/games/#{escape(game)}/sessions/#{escape(session_id)}/own-relations", read_timeout: VIEW_READ_TIMEOUT)
        .fetch("relations")
    end

    # All world tables (sect, nat, ship, plane, land, nuke) from a deity
    # session, decoded by the gateway with the passwd field stripped from nat
    # records. Returns {"tables" => {"sect" => [...], "nat" => [...], ...}}.
    # Used by the snapshot capture job after each update.
    def capture_world(game:, session_id:)
      get("/games/#{escape(game)}/sessions/#{escape(session_id)}/world", read_timeout: SNAPSHOT_READ_TIMEOUT)
        .fetch("tables")
    end

    def close_session(game:, session_id:)
      request(Net::HTTP::Delete, "/games/#{escape(game)}/sessions/#{escape(session_id)}")
      true
    end

    def sessions(game:)
      get("/games/#{escape(game)}/sessions").fetch("sessions")
    end

    # The session this country's player has open now, as #open_session
    # describes it, or nil. Opens nothing, and never answers with a deity
    # session or another country's.
    def player_session(game:, country:)
      sessions(game: game).find { |session| session["country"] == country && !session["deity"] }
    end

    private

    # The payload is a positional hash rather than keywords, so that adding a
    # keyword here can never silently swallow a payload key.
    def post(path, payload, read_timeout: READ_TIMEOUT)
      request(Net::HTTP::Post, path, payload, read_timeout: read_timeout)
    end

    def get(path, read_timeout: READ_TIMEOUT) = request(Net::HTTP::Get, path, read_timeout: read_timeout)

    def request(type, path, payload = nil, read_timeout: READ_TIMEOUT)
      uri = URI.join(base_url, path)
      message = type.new(uri)
      message["Authorization"] = "Bearer #{ENV['EMPIRE_GATEWAY_SECRET']}"
      if payload
        message["Content-Type"] = "application/json"
        message.body = JSON.generate(payload)
      end

      interpret(send_request(uri, message, read_timeout))
    end

    def send_request(uri, message, read_timeout)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = read_timeout
      http.request(message)
    rescue ::Timeout::Error, IOError, SystemCallError, Net::HTTPBadResponse => e
      Rails.logger.warn("[empire-gateway] unreachable: #{e.class}: #{e.message}")
      raise Unavailable, "The game server is not responding."
    end

    # Matched on the numeric code rather than on Net::HTTP's response classes,
    # whose names for the less common statuses vary between Ruby versions.
    def interpret(response)
      body = parse(response.body)
      status = response.code.to_i

      case status
      when 200..299 then body
      when 404 then raise UnknownSession, "That session is no longer open."
      when 409 then raise SanctuaryBlocked, body["error"].presence || "This country has not broken sanctuary yet."
      when 423 then raise AwaitingAnswer, body["error"].presence || "The game server is waiting for an answer."
      when 422 then raise Refused, body["error"].presence || "The game server would not accept that."
      when 504 then raise ReplyTimeout, body["error"].presence || "The game server did not reply in time."
      else
        Rails.logger.warn("[empire-gateway] #{status}: #{body['error']}")
        raise Error, "The game server could not do that."
      end
    end

    def parse(raw)
      return {} if raw.blank?

      parsed = JSON.parse(raw)
      parsed.is_a?(Hash) ? parsed : {}
    rescue JSON::ParserError
      {}
    end

    def base_url = ENV.fetch("EMPIRE_GATEWAY_URL", "http://127.0.0.1:8080")

    def escape(segment) = URI.encode_www_form_component(segment.to_s)
  end
end
