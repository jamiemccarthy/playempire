require "json"
require "rack"
require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

RSpec.describe Empire::API do
  let(:secret) { "shared-secret" }
  let(:connections) { [] }

  let(:registry) do
    Empire::Registry.new(
      connect: lambda {
        ScriptedConnection.new([ ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640" ],
                               block_at_end: true)
          .tap { |connection| connections << connection }
      },
      handler_for: ->(_entry) { RecordingHandler.new }
    )
  end

  subject(:app) { described_class.new(registry: registry, secret: secret) }

  def call(method, path, body: nil, token: secret)
    env = Rack::MockRequest.env_for(
      path,
      method: method,
      input: body ? JSON.generate(body) : ""
    )
    env["HTTP_AUTHORIZATION"] = "Bearer #{token}" if token
    status, headers, parts = app.call(env)
    payload = parts.to_a.join
    json = headers["content-type"].to_s.start_with?("application/json") && !payload.empty?
    [ status, json ? JSON.parse(payload) : payload ]
  end

  def open_session
    _status, body = call("POST", "/games/alpha/sessions",
                         body: { country: "1", password: "secret" })
    body.fetch("session")
  end

  def wait_until(seconds: 2)
    deadline = Time.now + seconds
    sleep 0.005 until yield || Time.now > deadline
    yield
  end

  describe "authentication" do
    it "lets the health check through without a secret, so a proxy can use it" do
      status, = call("GET", "/up", token: nil)

      expect(status).to eq(200)
    end

    it "refuses a request with no secret" do
      status, = call("GET", "/games/alpha/sessions", token: nil)

      expect(status).to eq(401)
    end

    it "refuses a request with the wrong secret" do
      status, = call("GET", "/games/alpha/sessions", token: "not-the-secret")

      expect(status).to eq(401)
    end

    it "refuses everything when no secret is configured, rather than letting everything through" do
      open_app = described_class.new(registry: registry, secret: "")
      env = Rack::MockRequest.env_for("/games/alpha/sessions")
      env["HTTP_AUTHORIZATION"] = "Bearer "
      status, = open_app.call(env)

      expect(status).to eq(401)
    end
  end

  describe "opening a session" do
    it "logs in and reports the session" do
      status, body = call("POST", "/games/alpha/sessions",
                          body: { country: "1", password: "secret" })

      expect(status).to eq(201)
      expect(body["session"]["country"]).to eq("1")
      expect(body["session"]["phase"]).to eq("playing")
    end

    it "never echoes the password back" do
      _status, body = call("POST", "/games/alpha/sessions",
                           body: { country: "1", password: "hunter2" })

      expect(JSON.generate(body)).not_to include("hunter2")
    end

    it "rejects a request with no country" do
      status, body = call("POST", "/games/alpha/sessions", body: { password: "secret" })

      expect(status).to eq(400)
      expect(body["error"]).to match(/country and password/)
    end

    it "reports a rejected password as a bad gateway rather than a bad request" do
      failing = described_class.new(
        registry: Empire::Registry.new(
          connect: -> { ScriptedConnection.new([ "2 ready", "0 ok", "0 ok", "0 ok",
                                                 "a password bad, logging entry" ]) },
          handler_for: ->(_entry) { RecordingHandler.new }
        ),
        secret: secret
      )
      env = Rack::MockRequest.env_for("/games/alpha/sessions", method: "POST",
                                      input: JSON.generate(country: "1", password: "wrong"))
      env["HTTP_AUTHORIZATION"] = "Bearer #{secret}"
      status, = failing.call(env)

      expect(status).to eq(502)
    end
  end

  describe "sending input" do
    it "passes the line to the session" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }
      status, = call("POST", "/games/alpha/sessions/#{session['id']}/input",
                     body: { line: "version" })

      expect(status).to eq(202)
      expect(connections.last.sent).to include("version")
    end

    it "reports input the session will not send" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }
      status, body = call("POST", "/games/alpha/sessions/#{session['id']}/input",
                          body: { line: "version > /tmp/pwned" })

      expect(status).to eq(422)
      expect(body["error"]).to match(/redirection/)
    end

    it "reports a session this process does not hold" do
      status, = call("POST", "/games/alpha/sessions/nope/input", body: { line: "version" })

      expect(status).to eq(404)
    end

    it "rejects a request with no line" do
      session = open_session
      status, = call("POST", "/games/alpha/sessions/#{session['id']}/input", body: {})

      expect(status).to eq(400)
    end
  end

  describe "listing and closing" do
    it "lists the sessions for one game only" do
      open_session
      call("POST", "/games/beta/sessions", body: { country: "9", password: "secret" })
      _status, body = call("GET", "/games/alpha/sessions")

      expect(body["sessions"].map { |session| session["country"] }).to eq([ "1" ])
    end

    it "closes a session" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }
      status, = call("DELETE", "/games/alpha/sessions/#{session['id']}")

      expect(status).to eq(204)
      expect(registry.entries).to be_empty
    end
  end

  describe "anything else" do
    it "reports an endpoint that does not exist" do
      status, = call("GET", "/games/alpha/nonsense")

      expect(status).to eq(404)
    end

    it "reports a body that is not JSON" do
      env = Rack::MockRequest.env_for("/games/alpha/sessions", method: "POST", input: "{not json")
      env["HTTP_AUTHORIZATION"] = "Bearer #{secret}"
      status, = app.call(env)

      expect(status).to eq(400)
    end
  end
end
