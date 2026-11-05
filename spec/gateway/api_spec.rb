require "json"
require "rack"
require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

RSpec.describe Empire::API do
  let(:secret) { "shared-secret" }
  let(:connections) { [] }

  let(:registry) do
    Empire::Registry.new(
      connect: lambda { |_game|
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

  # R-11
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

    it "reports the BTUs from the last command prompt" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      _status, body = call("GET", "/games/alpha/sessions")

      expect(body["sessions"].map { |each| each["btus"] }).to eq([ 640 ])
    end

    # R-78
    it "never echoes the password back" do
      _status, body = call("POST", "/games/alpha/sessions",
                           body: { country: "1", password: "hunter2" })

      expect(JSON.generate(body)).not_to include("hunter2")
    end

    # R-37
    it "hands the session the journal sequence Rails holds" do
      allow(registry).to receive(:open).and_call_original

      status, = call("POST", "/games/alpha/sessions",
                     body: { country: "1", password: "secret", journal_after: 41 })

      expect(status).to eq(201)
      expect(registry).to have_received(:open).with(hash_including(journal_after: 41))
    end

    it "rejects a journal sequence that isn't a whole number" do
      status, body = call("POST", "/games/alpha/sessions",
                          body: { country: "1", password: "secret", journal_after: "41" })

      expect(status).to eq(400)
      expect(body["error"]).to match(/journal_after/)
    end

    it "rejects a request with no country" do
      status, body = call("POST", "/games/alpha/sessions", body: { password: "secret" })

      expect(status).to eq(400)
      expect(body["error"]).to match(/country and password/)
    end

    # R-11
    it "reports a rejected password as a bad gateway rather than a bad request" do
      failing = described_class.new(
        registry: Empire::Registry.new(
          connect: ->(_game) { ScriptedConnection.new([ "2 ready", "0 ok", "0 ok", "0 ok",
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

    # R-11
    it "reports input the session will not send" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }
      status, body = call("POST", "/games/alpha/sessions/#{session['id']}/input",
                          body: { line: "version > /tmp/pwned" })

      expect(status).to eq(422)
      expect(body["error"]).to match(/redirection/)
    end

    # R-11
    it "reports a session this process does not hold" do
      status, = call("POST", "/games/alpha/sessions/nope/input", body: { line: "version" })

      expect(status).to eq(404)
    end

    # R-81
    it "passes the expected prompt to the session, which refuses a line when it differs" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }
      status, body = call("POST", "/games/alpha/sessions/#{session['id']}/input",
                          body: { line: "version", expect: { awaiting: "argument", question: "Name? " } })

      expect(status).to eq(422)
      expect(body["error"]).to match(/prompt changed/)
      expect(connections.last.sent).not_to include("version")
    end

    it "rejects an expected prompt that isn't an object" do
      session = open_session
      status, = call("POST", "/games/alpha/sessions/#{session['id']}/input",
                     body: { line: "version", expect: "command" })

      expect(status).to eq(400)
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

    # R-11
    it "reports a body that is not JSON" do
      env = Rack::MockRequest.env_for("/games/alpha/sessions", method: "POST", input: "{not json")
      env["HTTP_AUTHORIZATION"] = "Bearer #{secret}"
      status, = app.call(env)

      expect(status).to eq(400)
    end
  end

  describe "POST /games/:game/sessions/:id/command" do
    # The synchronous half: the caller gets the output in the response rather
    # than waiting for it to arrive at Rails through the callback.
    let(:registry) do
      Empire::Registry.new(
        connect: lambda { |_game|
          ReactiveConnection.new(
            [ ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640" ],
            replies: { "version" => [ "1 Wolfpack Empire 4.4.1", "6 0 640" ] }
          ).tap { |connection| connections << connection }
        },
        handler_for: ->(_entry) { RecordingHandler.new }
      )
    end

    it "returns what the command printed" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      status, body = call("POST", "/games/alpha/sessions/#{session['id']}/command",
                          body: { line: "version" })

      expect(status).to eq(200)
      lines = body.dig("batch", "lines").map { |line| line["runs"].map { |run| run["text"] }.join }
      expect(lines).to eq([ "Wolfpack Empire 4.4.1" ])
    end

    it "answers 400 without a line" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      status, body = call("POST", "/games/alpha/sessions/#{session['id']}/command", body: {})

      expect(status).to eq(400)
      expect(body["error"]).to match(/line is required/)
    end

    it "answers 404 for a session it does not hold" do
      status, = call("POST", "/games/alpha/sessions/nope/command", body: { line: "version" })

      expect(status).to eq(404)
    end

    # R-11
    it "answers 504 when the server says nothing back in time" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      status, body = call("POST", "/games/alpha/sessions/#{session['id']}/command",
                          body: { line: "census", timeout: 0.1 })

      expect(status).to eq(504)
      expect(body["error"]).to match(/no reply/)
    end
  end

  describe "GET /games/:game/sessions/:id/map" do
    # SectorMapView's own gathering and decoding is covered against real
    # fixtures in sector_map_view_spec.rb; this only has to prove the route
    # finds the right session and turns what comes back into JSON.
    it "returns the cells SectorMapView composites for that session" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      cells = [ { x: 0, y: 0, char: "c", tier: "owned", sect: { civil: 1000 } } ]
      allow(Empire::SectorMapView).to receive(:fetch)
        .with(registry.find(session["id"]).session)
        .and_return(cells)

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/map")

      expect(status).to eq(200)
      expect(body["cells"]).to eq(
        [ { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => { "civil" => 1000 } } ]
      )
    end

    it "answers 404 for a session it does not hold" do
      status, = call("GET", "/games/alpha/sessions/nope/map")

      expect(status).to eq(404)
    end

    # R-17
    it "answers 409 when the country has not broken sanctuary" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      allow(Empire::SectorMapView).to receive(:fetch).and_raise(Empire::SanctuaryBlocked)

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/map")

      expect(status).to eq(409)
      expect(body["error"]).to match(/sanctuary/)
    end

    # Distinct from the 504 a busy session gets: nothing timed out, and the
    # caller should stop asking until the player has answered.
    # R-11
    it "answers 423 while the session is waiting on the player's answer" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      allow(Empire::SectorMapView).to receive(:fetch).and_raise(Empire::AwaitingAnswer)

      status, = call("GET", "/games/alpha/sessions/#{session['id']}/map")

      expect(status).to eq(423)
    end
  end

  describe "GET /games/:game/sessions/:id/nation" do
    # NationView's own gathering and decoding is covered against real
    # fixtures in nation_view_spec.rb; this only has to prove the route finds
    # the right session and turns what comes back into JSON.
    it "returns what NationView gathers for that session" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      payload = { country: { money: 27487 }, ships: [], planes: [], land: [], nukes: [] }
      allow(Empire::NationView).to receive(:fetch)
        .with(registry.find(session["id"]).session)
        .and_return(payload)

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/nation")

      expect(status).to eq(200)
      expect(body).to eq(
        "country" => { "money" => 27487 }, "ships" => [], "planes" => [], "land" => [], "nukes" => []
      )
    end

    it "answers 404 for a session it does not hold" do
      status, = call("GET", "/games/alpha/sessions/nope/nation")

      expect(status).to eq(404)
    end

    # R-17
    it "answers 409 when the country has not broken sanctuary" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      allow(Empire::NationView).to receive(:fetch).and_raise(Empire::SanctuaryBlocked)

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/nation")

      expect(status).to eq(409)
      expect(body["error"]).to match(/sanctuary/)
    end
  end

  describe "GET /games/:game/sessions/:id/news" do
    # NewsView's gathering and decoding is covered in news_view_spec.rb; this
    # proves the route finds the session and turns the result into JSON.
    it "returns what NewsView gathers for that session" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      items = [ { actor: 1, action: 28, victim: 2, times: 1, duration: 0, time: 1_792_540_000,
                  story: [ "declares TOTAL WAR on %s", "x" ] } ]
      allow(Empire::NewsView).to receive(:fetch).with(registry.find(session["id"]).session).and_return(items)

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/news")

      expect(status).to eq(200)
      expect(body["news"].first).to include("actor" => 1, "victim" => 2, "story" => [ "declares TOTAL WAR on %s", "x" ])
    end

    it "answers 409 when the country has not broken sanctuary" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      allow(Empire::NewsView).to receive(:fetch).and_raise(Empire::SanctuaryBlocked)

      status, = call("GET", "/games/alpha/sessions/#{session['id']}/news")

      expect(status).to eq(409)
    end
  end

  describe "GET /games/:game/sessions/:id/own-relations" do
    # R-101
    it "reads the relations through the player's own session, not a deity's" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      records = [ { uid: 1, relations: [ "allied", nil ] } ]
      allow(Empire::PlayerRelationsView).to receive(:fetch).with(registry.find(session["id"]).session).and_return(records)

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/own-relations")

      expect(status).to eq(200)
      expect(body).to eq("relations" => [ { "uid" => 1, "relations" => [ "allied", nil ] } ])
    end

    it "answers 409 when the country has not broken sanctuary" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      allow(Empire::PlayerRelationsView).to receive(:fetch).and_raise(Empire::SanctuaryBlocked)

      status, = call("GET", "/games/alpha/sessions/#{session['id']}/own-relations")

      expect(status).to eq(409)
    end
  end

  describe "GET /games/:game/sessions/:id/relations" do
    it "returns what RelationsView gathers for a deity session" do
      _status, body = call("POST", "/games/alpha/sessions",
                           body: { country: "POGO", password: "peter", deity: true })
      session = body.fetch("session")

      records = [ { uid: 1, relations: [ "allied", "neutral" ] } ]
      allow(Empire::RelationsView).to receive(:fetch).and_return(records)

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/relations")

      expect(status).to eq(200)
      expect(body).to eq("relations" => [ { "uid" => 1, "relations" => [ "allied", "neutral" ] } ])
    end

    # R-79
    it "answers 403 for a non-deity session" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/relations")

      expect(status).to eq(403)
      expect(body["error"]).to match(/deity/)
    end

    it "answers 404 for a session it does not hold" do
      status, = call("GET", "/games/alpha/sessions/nope/relations")

      expect(status).to eq(404)
    end
  end

  describe "GET /games/:game/sessions/:id/world" do
    def open_deity_session
      _status, body = call("POST", "/games/alpha/sessions",
                           body: { country: "POGO", password: "peter", deity: true })
      body.fetch("session")
    end

    # R-79
    it "answers 403 for a non-deity session" do
      session = open_session
      wait_until { registry.find(session["id"]).session.idle? }

      status, body = call("GET", "/games/alpha/sessions/#{session['id']}/world")

      expect(status).to eq(403)
      expect(body["error"]).to match(/deity/)
    end

    it "answers 404 for a session it does not hold" do
      status, = call("GET", "/games/alpha/sessions/nope/world")

      expect(status).to eq(404)
    end
  end
end
