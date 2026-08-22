require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

# Session#run is the synchronous half of the client: send a line, get the batch
# it produced, instead of handing that batch to the handler. Setup and
# administration use it; a player's session never does.
RSpec.describe Empire::Session, "#run" do
  let(:handler) { RecordingHandler.new }

  def playing(*script, interceptions: [], silences: [])
    connection = ScriptedConnection.new(
      ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640", *script, block_at_end: true
    )
    session = described_class.new(
      connection: connection, country: "POGO", password: "secret", handler: handler,
      interceptions: interceptions, silences: silences
    )
    session.login
    session.poll
    handler.batches.clear
    reader = Thread.new { loop { break unless session.poll } }
    [ session, connection, reader ]
  end

  def stop(session, reader)
    session.close
    reader.kill
  end

  it "returns the lines the command printed, and not through the handler" do
    session, _connection, reader = playing("1 Wolfpack Empire 4.4.1", "6 0 639")

    batch = session.run("version")

    expect(batch[:lines].map { |line| line[:runs].map { |run| run[:text] }.join })
      .to eq([ "Wolfpack Empire 4.4.1" ])
    expect(batch[:prompt][:type]).to eq(:command)
    expect(handler.batches).to be_empty
  ensure
    stop(session, reader)
  end

  it "stops at an argument prompt, so a question comes back rather than hanging" do
    session, _connection, reader = playing("4 Are you sure? ")

    batch = session.run("add 1 Freedonia secret p")

    expect(batch[:prompt]).to eq({ type: :argument, text: "Are you sure? " })
  ensure
    stop(session, reader)
  end

  it "raises rather than waiting forever when the server says nothing" do
    session, _connection, reader = playing

    expect { session.run("version", timeout: 0.1) }
      .to raise_error(Empire::CommandTimeout, /0.1s/)
  ensure
    stop(session, reader)
  end

  it "answers an intercepted command itself, without reaching the server" do
    interception = Empire::Session::Interception.new(
      command: "players", minimum_abbreviation: 4, respond: ->(_line) { [ "not here" ] }
    )
    session, connection, reader = playing(interceptions: [ interception ])
    before = connection.sent.size

    batch = session.run("players")

    expect(batch[:lines].first[:runs].first[:text]).to eq("not here")
    expect(connection.sent.size).to eq(before)
  ensure
    stop(session, reader)
  end

  it "refuses a second command while one is still in flight" do
    session, _connection, reader = playing
    waiting = Thread.new { session.run("version", timeout: 2) rescue nil }
    sleep 0.05

    expect { session.run("version") }
      .to raise_error(Empire::RefusedInput, /already in flight/)
  ensure
    waiting&.kill
    stop(session, reader)
  end

  describe "a silenced command" do
    let(:silence) do
      Empire::Session::Silence.new(
        reason: :password, matches: ->(line) { line.start_with?("edit c") }
      )
    end

    it "comes back with no lines and the reason the output was dropped" do
      session, _connection, reader = playing(
        "1 Country representative of Freedonia (#1) changed from old to new",
        "6 0 640", silences: [ silence ]
      )

      batch = session.run("edit c 1 r hunter2")

      expect(batch[:lines]).to be_empty
      expect(batch[:discarded]).to eq(:password)
      expect(batch[:prompt][:type]).to eq(:command)
    ensure
      stop(session, reader)
    end

    it "still reaches the server, so the command actually runs" do
      session, connection, reader = playing(
        "1 changed from old to new", "6 0 640", silences: [ silence ]
      )

      session.run("edit c 1 r hunter2")

      expect(connection.sent).to include("edit c 1 r hunter2")
    ensure
      stop(session, reader)
    end

    it "lets the next command's output through again" do
      connection = ReactiveConnection.new(
        ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640",
        replies: {
          "edit c 1 r hunter2" => [ "1 changed from old to new", "6 0 640" ],
          "version" => [ "1 Wolfpack Empire 4.4.1", "6 0 640" ]
        }
      )
      session = described_class.new(
        connection: connection, country: "POGO", password: "secret",
        handler: handler, silences: [ silence ]
      )
      session.login
      session.poll
      reader = Thread.new { loop { break unless session.poll } }
      session.run("edit c 1 r hunter2")

      batch = session.run("version")

      expect(batch[:lines].first[:runs].first[:text]).to eq("Wolfpack Empire 4.4.1")
      expect(batch[:discarded]).to be_nil
    ensure
      stop(session, reader)
    end

    it "stays silenced across a question the command asks" do
      connection = ReactiveConnection.new(
        ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640",
        replies: {
          "edit c 1 r" => [ "4 Representative? " ],
          "hunter2" => [ "1 changed from old to hunter2", "6 0 640" ]
        }
      )
      session = described_class.new(
        connection: connection, country: "POGO", password: "secret",
        handler: handler, silences: [ silence ]
      )
      session.login
      session.poll
      handler.batches.clear
      reader = Thread.new { loop { break unless session.poll } }
      session.run("edit c 1 r")

      # The answer is a line of its own, and answering must not be read as
      # starting a command that carries no password.
      session.send_line("hunter2")
      sleep 0.05

      expect(handler.batches).to be_empty
    ensure
      stop(session, reader)
    end

    it "keeps the output away from the handler when nobody is running it synchronously" do
      session, _connection, reader = playing(
        "1 changed from old to new", "6 0 640", silences: [ silence ]
      )

      session.send_line("edit c 1 r hunter2")
      sleep 0.05

      expect(handler.batches).to be_empty
    ensure
      stop(session, reader)
    end
  end
end
