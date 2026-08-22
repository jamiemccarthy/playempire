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

  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 10

  class << self
    def open_session(game:, country:, password:, deity: false)
      body = post("/games/#{escape(game)}/sessions",
                  country: country, password: password, deity: deity)
      body.fetch("session")
    end

    def send_line(game:, session_id:, line:)
      post("/games/#{escape(game)}/sessions/#{escape(session_id)}/input", line: line)
      true
    end

    def close_session(game:, session_id:)
      request(Net::HTTP::Delete, "/games/#{escape(game)}/sessions/#{escape(session_id)}")
      true
    end

    def sessions(game:)
      get("/games/#{escape(game)}/sessions").fetch("sessions")
    end

    private

    def post(path, payload) = request(Net::HTTP::Post, path, payload)
    def get(path) = request(Net::HTTP::Get, path)

    def request(type, path, payload = nil)
      uri = URI.join(base_url, path)
      message = type.new(uri)
      message["Authorization"] = "Bearer #{ENV['EMPIRE_GATEWAY_SECRET']}"
      if payload
        message["Content-Type"] = "application/json"
        message.body = JSON.generate(payload)
      end

      interpret(send_request(uri, message))
    end

    def send_request(uri, message)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      http.request(message)
    rescue Timeout::Error, IOError, SystemCallError, Net::HTTPBadResponse => e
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
      when 422 then raise Refused, body["error"].presence || "The game server would not accept that."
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
