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

    expect(batch[:prompt]).to eq({ type: :argument, text: "Are you sure? ", command: "add" })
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

  # R-5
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

  # R-8
  it "waits for the first command's slot to free, rather than refusing a second outright" do
    # ReactiveConnection, not ScriptedConnection: it replies to a line only
    # once that line is actually sent, so "census"'s reply can't be drained
    # by the reader thread before the second #run call is what sends it.
    connection = ReactiveConnection.new(
      ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640",
      replies: {
        "version" => [ "1 Wolfpack Empire 4.4.1", "6 0 640" ],
        "census" => [ "1 census output", "6 0 640" ]
      }
    )
    session = described_class.new(
      connection: connection, country: "POGO", password: "secret", handler: handler
    )
    session.login
    session.poll
    reader = Thread.new { loop { break unless session.poll } }

    results = Queue.new
    first = Thread.new { results << [ :first, session.run("version") ] }
    sleep 0.05
    second = Thread.new { results << [ :second, session.run("census") ] }
    outcomes = {}
    2.times do
      key, batch = results.pop
      outcomes[key] = batch
    end

    expect(outcomes[:first][:lines].first[:runs].first[:text]).to eq("Wolfpack Empire 4.4.1")
    expect(outcomes[:second][:lines].first[:runs].first[:text]).to eq("census output")
    # "census" only went out after "version"'s full exchange finished.
    expect(connection.sent.last(2)).to eq([ "version", "census" ])
  ensure
    first&.kill
    second&.kill
    stop(session, reader)
  end

  # The map and nation panes read a player's live session through #run while
  # that player is typing at it. A command of theirs that asked a question
  # parks the session at an argument prompt until they answer, which no amount
  # of waiting shortens, so #run says so at once instead of burning its
  # wait_timeout on it.
  # R-8
  it "refuses at once, rather than waiting, while the server holds a question" do
    session, _connection, reader = playing("4 Are you sure? ")
    session.run("add 1 Freedonia secret p")

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    expect { session.run("version", wait_timeout: 5) }
      .to raise_error(Empire::AwaitingAnswer, /waiting for an answer/)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1
  ensure
    stop(session, reader)
  end

  # R-8
  it "gives up after wait_timeout if the previous command never frees its slot" do
    session, _connection, reader = playing
    waiting = Thread.new { session.run("version", timeout: 2) rescue nil }
    sleep 0.05

    expect { session.run("version", wait_timeout: 0.1) }
      .to raise_error(Empire::CommandTimeout, /0.1s/)
  ensure
    waiting&.kill
    stop(session, reader)
  end

  # R-8
  it "never lets a reply meant for an already in-flight async command land in #run's queue" do
    # A plain #send_line (an ordinary player command) is already in flight
    # when #run tries to start. #run must wait for that command's own reply
    # to reach the handler before claiming @waiting for itself -- claiming it
    # any earlier would let that reply be routed to #run's queue instead.
    connection = ScriptedConnection.new(
      ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640",
      "1 you have $100", "6 0 640",
      "1 Wolfpack Empire 4.4.1", "6 0 640",
      block_at_end: true
    )
    session = described_class.new(
      connection: connection, country: "POGO", password: "secret", handler: handler
    )
    session.login
    session.poll # server ready for the first line
    handler.batches.clear # the empty batch that first prompt itself delivers

    session.send_line("money")

    results = Queue.new
    runner = Thread.new { results << session.run("version") }
    sleep 0.05
    expect(connection.sent.last).to eq("money") # "version" still waiting its turn

    session.poll # money's output line
    session.poll # money's prompt -- must reach the handler, not #run's queue
    sleep 0.05
    expect(connection.sent.last).to eq("version") # now sent, on its own turn

    session.poll # version's output line
    session.poll # version's prompt -- completes the #run call
    batch = results.pop(timeout: 1)

    expect(handler.batches.size).to eq(1)
    expect(handler.batches.first[:lines].first[:runs].first[:text]).to eq("you have $100")
    expect(batch[:lines].first[:runs].first[:text]).to eq("Wolfpack Empire 4.4.1")
  ensure
    runner&.kill
    session&.close
  end

  # R-8
  it "does not treat someone else's argument prompt as its own turn" do
    # A live command (the player's own, sent via #send_line) has an argument
    # prompt open and unanswered -- "desig? ", not yet "sea". #run must not
    # send its own line into that: sending "version" while the question is
    # still open would land as *the answer to that question*
    # (write_ready_line treats any non-command @awaiting as "answer this"),
    # not as a fresh command -- which is how "xdump sect *" once ended up
    # answering an unrelated `designate` prompt and got "Usage: designate
    # <SECTS> <type>" back as if it were xdump's own reply.
    #
    # It refuses rather than queueing behind the question: only the player
    # closes that prompt, on their own schedule, and the caller here is a web
    # request that would otherwise hold a thread until they got round to it.
    connection = ReactiveConnection.new(
      ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640",
      replies: {
        "designate -1,-1 " => [ "4 desig? " ],
        "sea" => [ "1 changed to sea", "6 0 640" ],
        "version" => [ "1 Wolfpack Empire 4.4.1", "6 0 640" ]
      }
    )
    session = described_class.new(
      connection: connection, country: "POGO", password: "secret", handler: handler
    )
    session.login
    session.poll
    handler.batches.clear
    reader = Thread.new { loop { break unless session.poll } }

    session.send_line("designate -1,-1 ")
    sleep 0.05 # the argument prompt has arrived; @awaiting == :argument

    expect { session.run("version") }.to raise_error(Empire::AwaitingAnswer)
    expect(connection.sent.last).to eq("designate -1,-1 ") # "version" was never sent as the answer

    session.send_line("sea") # the player answers their own question
    sleep 0.05

    batch = session.run("version") # and now there is a command prompt to use
    expect(connection.sent.last).to eq("version")
    expect(batch[:lines].first[:runs].first[:text]).to eq("Wolfpack Empire 4.4.1")
  ensure
    stop(session, reader)
  end

  # R-6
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

    # The server prints only after the line is sent, so nothing can arrive
    # before the session knows to silence it.
    def asking_after_record(silence)
      connection = ReactiveConnection.new(
        ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640",
        replies: { "edit c 1" => [ "1 Representative <r>: hunter2", "4 Command? " ] }
      )
      session = described_class.new(
        connection: connection, country: "POGO", password: "secret",
        handler: handler, silences: [ silence ]
      )
      session.login
      session.poll
      handler.batches.clear
      [ session, Thread.new { loop { break unless session.poll } } ]
    end

    it "drops what the command printed before its first question, and returns the question" do
      session, reader = asking_after_record(silence)

      batch = session.run("edit c 1")

      expect(batch[:lines]).to be_empty
      expect(batch[:discarded]).to eq(:password)
      expect(batch[:prompt]).to include(type: :argument, text: "Command? ")
    ensure
      stop(session, reader)
    end

    it "gives the handler only the question when nobody is running it synchronously" do
      session, reader = asking_after_record(silence)

      session.send_line("edit c 1")
      sleep 0.05

      expect(handler.batches.length).to eq(1)
      expect(handler.batches.first[:lines]).to be_empty
      expect(handler.batches.first[:prompt]).to include(type: :argument, text: "Command? ")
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
