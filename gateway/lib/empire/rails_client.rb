require "json"
require "net/http"
require "uri"

module Empire
  # Posts a session's output to Rails.
  #
  # Rails owns every template. This decides only when to post and what shape
  # the JSON is; nothing here renders anything, and the gateway holds no view
  # of its own.
  class RailsClient
    def initialize(base_url:, secret:, logger: nil, open_timeout: 2, read_timeout: 5)
      @base_uri = URI.parse(base_url)
      @secret = secret
      @logger = logger
      @open_timeout = open_timeout
      @read_timeout = read_timeout
    end

    # Addressed by country rather than by session, because the country is the
    # durable identity: a page left open stays subscribed to the right stream
    # even if the gateway restarts and opens a new session underneath it. The
    # session id rides in the body, for correlating with the gateway's log.
    def post_output(game:, country:, session_id:, payload:)
      path = "/internal/games/#{encode(game)}/countries/#{encode(country)}/output"
      # Wrapped in a root key so the controller can screen it with
      # params.expect, which is what Rails 8 wants for a nested body.
      post(path, output: payload.merge(session_id: session_id))
    end

    private

    def post(path, payload)
      uri = URI.join(@base_uri, path)
      request = Net::HTTP::Post.new(uri)
      request["Content-Type"] = "application/json"
      request["Authorization"] = "Bearer #{@secret}"
      request.body = JSON.generate(payload)

      response = http(uri).request(request)
      return true if response.is_a?(Net::HTTPSuccess)

      log("Rails refused #{path}: #{response.code}")
      false
    rescue Timeout::Error, IOError, SystemCallError, Net::HTTPBadResponse => error
      # Output is dropped rather than queued. A session that cannot reach Rails
      # has nowhere to put what it read, and blocking the reading thread on a
      # retry would back up the Empire socket behind it.
      log("Rails unreachable for #{path}: #{error.class}")
      false
    end

    def http(uri)
      Net::HTTP.new(uri.host, uri.port).tap do |connection|
        connection.use_ssl = uri.scheme == "https"
        connection.open_timeout = @open_timeout
        connection.read_timeout = @read_timeout
      end
    end

    def encode(segment) = URI.encode_www_form_component(segment.to_s)

    def log(message) = @logger&.warn(message)
  end
end
