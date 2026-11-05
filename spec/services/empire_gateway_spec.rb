require "rails_helper"

RSpec.describe EmpireGateway, type: :service do
  let(:base) { "http://gateway.test:8080" }
  let(:secret) { "shared-gateway-secret" }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("EMPIRE_GATEWAY_SECRET").and_return(secret)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("EMPIRE_GATEWAY_URL", anything).and_return(base)
  end

  describe ".up?" do
    it "is true when the health check answers 200, without sending the secret" do
      request = stub_request(:get, "#{base}/up").to_return(status: 200, body: "ok")

      expect(EmpireGateway.up?).to be true
      expect(request.with { |req| req.headers["Authorization"].nil? }).to have_been_made
    end

    it "is false when the gateway doesn't answer" do
      stub_request(:get, "#{base}/up").to_timeout

      expect(EmpireGateway.up?).to be false
    end

    it "is false for any other answer" do
      stub_request(:get, "#{base}/up").to_return(status: 503)

      expect(EmpireGateway.up?).to be false
    end
  end

  describe ".open_session" do
    it "sends the country and password, and returns the session" do
      request = stub_request(:post, "#{base}/games/alpha/sessions")
        .with(
          headers: { "Authorization" => "Bearer #{secret}" },
          body: { country: "1", password: "hunter2", deity: false }
        )
        .to_return(status: 201, body: { session: { id: "abc", phase: "playing" } }.to_json,
                   headers: { "Content-Type" => "application/json" })

      session = described_class.open_session(game: "alpha", country: "1", password: "hunter2")

      expect(session["id"]).to eq("abc")
      expect(request).to have_been_requested
    end

    # R-37
    it "sends where the country's journal ends, when given" do
      request = stub_request(:post, "#{base}/games/alpha/sessions")
        .with(body: { country: "1", password: "hunter2", deity: false, journal_after: 41 })
        .to_return(status: 201, body: { session: { id: "abc", phase: "playing" } }.to_json,
                   headers: { "Content-Type" => "application/json" })

      described_class.open_session(game: "alpha", country: "1", password: "hunter2", journal_after: 41)

      expect(request).to have_been_requested
    end

    # A password Empire refuses is not something the player can fix by
    # retrying, so it must not look like an ordinary failure.
    it "raises when the gateway could not log in" do
      stub_request(:post, "#{base}/games/alpha/sessions")
        .to_return(status: 502, body: { error: "password rejected" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      expect { described_class.open_session(game: "alpha", country: "1", password: "wrong") }
        .to raise_error(EmpireGateway::Error)
    end
  end

  describe ".send_line" do
    it "posts the line to that session" do
      request = stub_request(:post, "#{base}/games/alpha/sessions/abc/input")
        .with(body: { line: "version" })
        .to_return(status: 202, body: "{}", headers: { "Content-Type" => "application/json" })

      described_class.send_line(game: "alpha", session_id: "abc", line: "version")

      expect(request).to have_been_requested
    end

    it "reports a session the gateway no longer holds" do
      stub_request(:post, "#{base}/games/alpha/sessions/gone/input")
        .to_return(status: 404, body: { error: "no session gone" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      expect { described_class.send_line(game: "alpha", session_id: "gone", line: "version") }
        .to raise_error(EmpireGateway::UnknownSession)
    end

    # The gateway's reason is written for a player to read — "redirection is
    # not available in this client" — so pass it through rather than replacing
    # it with something vaguer.
    it "passes through the reason a line was refused" do
      stub_request(:post, "#{base}/games/alpha/sessions/abc/input")
        .to_return(status: 422,
                   body: { error: "redirection is not available in this client" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      expect { described_class.send_line(game: "alpha", session_id: "abc", line: "x > y") }
        .to raise_error(EmpireGateway::Refused, /redirection/)
    end
  end

  describe "when the gateway is not answering" do
    it "raises Unavailable rather than letting a connection error escape" do
      stub_request(:post, "#{base}/games/alpha/sessions").to_raise(Errno::ECONNREFUSED)

      expect { described_class.open_session(game: "alpha", country: "1", password: "x") }
        .to raise_error(EmpireGateway::Unavailable)
    end

    it "raises Unavailable when it does not answer in time" do
      stub_request(:post, "#{base}/games/alpha/sessions").to_timeout

      expect { described_class.open_session(game: "alpha", country: "1", password: "x") }
        .to raise_error(EmpireGateway::Unavailable)
    end
  end

  describe ".close_session" do
    it "deletes the session" do
      request = stub_request(:delete, "#{base}/games/alpha/sessions/abc").to_return(status: 204)

      described_class.close_session(game: "alpha", session_id: "abc")

      expect(request).to have_been_requested
    end
  end

  describe ".run_command" do
    it "posts the line and returns the batch the gateway sent back" do
      stub = stub_request(:post, "#{base}/games/alpha/sessions/abc/command")
        .with(body: { line: "version", timeout: 30 }.to_json)
        .to_return(
          status: 200,
          body: { batch: { lines: [], prompt: { type: "command" }, discarded: nil } }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      batch = described_class.run_command(game: "alpha", session_id: "abc", line: "version")

      expect(stub).to have_been_requested
      expect(batch).to eq({ "lines" => [], "prompt" => { "type" => "command" }, "discarded" => nil })
    end

    it "raises ReplyTimeout when the gateway waited and gave up" do
      stub_request(:post, "#{base}/games/alpha/sessions/abc/command")
        .to_return(status: 504, body: { error: "no reply within 30s" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      expect { described_class.run_command(game: "alpha", session_id: "abc", line: "version") }
        .to raise_error(described_class::ReplyTimeout, /no reply/)
    end
  end

  describe ".sector_map" do
    it "returns the cells the gateway composited for that session" do
      stub_request(:get, "#{base}/games/alpha/sessions/abc/map")
        .to_return(status: 200,
                   body: { cells: [ { x: 0, y: 0, char: "c", tier: "owned", sect: { civil: 1000 } } ] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      cells = described_class.sector_map(game: "alpha", session_id: "abc")

      expect(cells).to eq(
        [ { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned", "sect" => { "civil" => 1000 } } ]
      )
    end

    it "raises SanctuaryBlocked when the country has not run break yet" do
      stub_request(:get, "#{base}/games/alpha/sessions/abc/map")
        .to_return(status: 409, body: { error: "This country has not broken sanctuary yet." }.to_json,
                   headers: { "Content-Type" => "application/json" })

      expect { described_class.sector_map(game: "alpha", session_id: "abc") }
        .to raise_error(described_class::SanctuaryBlocked, /sanctuary/)
    end

    it "raises AwaitingAnswer while the session is waiting on the player's answer" do
      stub_request(:get, "#{base}/games/alpha/sessions/abc/map")
        .to_return(status: 423, body: { error: "the session is waiting for an answer" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      expect { described_class.sector_map(game: "alpha", session_id: "abc") }
        .to raise_error(described_class::AwaitingAnswer, /waiting for an answer/)
    end
  end

  describe ".nation" do
    it "returns the nation summary and unit roster the gateway gathered for that session" do
      payload = { country: { money: 27487 }, ships: [], planes: [], land: [], nukes: [] }
      stub_request(:get, "#{base}/games/alpha/sessions/abc/nation")
        .to_return(status: 200, body: payload.to_json, headers: { "Content-Type" => "application/json" })

      nation = described_class.nation(game: "alpha", session_id: "abc")

      expect(nation).to eq(
        "country" => { "money" => 27487 }, "ships" => [], "planes" => [], "land" => [], "nukes" => []
      )
    end

    it "raises SanctuaryBlocked when the country has not run break yet" do
      stub_request(:get, "#{base}/games/alpha/sessions/abc/nation")
        .to_return(status: 409, body: { error: "This country has not broken sanctuary yet." }.to_json,
                   headers: { "Content-Type" => "application/json" })

      expect { described_class.nation(game: "alpha", session_id: "abc") }
        .to raise_error(described_class::SanctuaryBlocked, /sanctuary/)
    end
  end
end
