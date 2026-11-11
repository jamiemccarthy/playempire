require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

RSpec.describe Empire::Registry do
  let(:handlers) { [] }
  let(:connections) { [] }

  # Every session gets the same scripted output: a login, then one command
  # prompt, then a live server with nothing more to say.
  def build_registry(script: [ ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640" ], block_at_end: true)
    described_class.new(
      connect: lambda { |_game|
        ScriptedConnection.new(script, block_at_end: block_at_end)
          .tap { |connection| connections << connection }
      },
      handler_for: lambda { |entry|
        RecordingHandler.new.tap { |handler| handlers << [ entry, handler ] }
      }
    )
  end

  def wait_until(seconds: 2)
    deadline = Time.now + seconds
    sleep 0.005 until yield || Time.now > deadline
    yield
  end

  def handler_for(entry) = handlers.find { |registered, _| registered.id == entry.id }&.last

  describe "#open" do
    it "logs in and registers the session" do
      registry = build_registry
      entry = registry.open(game: "alpha", country: "1", password: "secret")

      expect(entry.session.phase).to eq(:playing)
      expect(registry.find(entry.id)).to eq(entry)
    end

    it "gives every session its own identifier" do
      registry = build_registry
      first = registry.open(game: "alpha", country: "1", password: "secret")
      second = registry.open(game: "alpha", country: "2", password: "secret")

      expect(first.id).not_to eq(second.id)
    end

    # Empire allows one playing connection per country and refuses a second.
    # Evicting the other one is possible — the `kill` login command exists for
    # it — but that has to be a deliberate act by the player, never something
    # that happens because two browser tabs were open.
    # R-9
    it "returns the session already held rather than opening a second one" do
      registry = build_registry
      first = registry.open(game: "alpha", country: "1", password: "secret")
      second = registry.open(game: "alpha", country: "1", password: "secret")

      expect(second.id).to eq(first.id)
      expect(registry.entries.size).to eq(1)
    end

    # R-37
    it "continues the journal after the sequence it is given, for a new session and one already open" do
      registry = build_registry
      first = registry.open(game: "alpha", country: "1", password: "secret")
      allow(first.session).to receive(:continue_journal_after).and_call_original

      registry.open(game: "alpha", country: "1", password: "secret", journal_after: 41)
      registry.open(game: "alpha", country: "1", password: "secret")

      expect(first.session).to have_received(:continue_journal_after).with(41).once
    end

    # R-9
    describe "when two opens arrive at once" do
      # The first connection waits for `release` before it answers, so a second
      # open starts while the first is still logging in.
      def build_held_registry(release)
        calls = 0
        described_class.new(
          connect: lambda { |_game|
            calls += 1
            release.pop if calls == 1
            ScriptedConnection.new([ ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640" ], block_at_end: true)
              .tap { |connection| connections << connection }
          },
          handler_for: ->(_entry) { RecordingHandler.new }
        )
      end

      it "opens one session for the same country and hands it to both" do
        release = Queue.new
        registry = build_held_registry(release)

        first = Thread.new { registry.open(game: "alpha", country: "1", password: "secret") }
        wait_until { connections.empty? && first.status == "sleep" }
        second = Thread.new { registry.open(game: "alpha", country: "1", password: "secret") }
        sleep 0.05
        release << true

        expect(second.value.id).to eq(first.value.id)
        expect(connections.size).to eq(1)
        expect(registry.entries.size).to eq(1)
      end

      it "doesn't make a different country wait for that login" do
        release = Queue.new
        registry = build_held_registry(release)

        first = Thread.new { registry.open(game: "alpha", country: "1", password: "secret") }
        wait_until { first.status == "sleep" }
        other = Thread.new { registry.open(game: "alpha", country: "2", password: "secret") }

        expect(other.join(2)).to be_truthy, "country 2's open waited on country 1's login"
        expect(other.value.session.phase).to eq(:playing)
      ensure
        release << true
        expect(first.value.id).not_to eq(other.value.id)
      end
    end

    # R-9
    it "treats the same country in a different game as a different session" do
      registry = build_registry
      first = registry.open(game: "alpha", country: "1", password: "secret")
      second = registry.open(game: "beta", country: "1", password: "secret")

      expect(second.id).not_to eq(first.id)
    end

    it "registers nothing when the login fails" do
      registry = build_registry(
        script: [ "2 Empire server ready", "0 hello", "0 ok", "0 ok",
                  "a password bad, logging entry" ],
        block_at_end: false
      )

      expect { registry.open(game: "alpha", country: "1", password: "wrong") }
        .to raise_error(Empire::LoginError)
      expect(registry.entries).to be_empty
    end

    it "reads on a thread of its own, so output arrives without being asked for" do
      registry = build_registry
      entry = registry.open(game: "alpha", country: "1", password: "secret")
      handler = handler_for(entry)

      expect(wait_until { handler.batches.any? }).to be_truthy
      expect(handler.batches.first[:prompt][:btus]).to eq(640)
    end

    it "records which session is the deity's" do
      registry = build_registry
      entry = registry.open(game: "alpha", country: "POGO", password: "secret", deity: true)

      expect(entry).to be_deity
    end

    it "holds deity sessions for two games at once without interference" do
      registry = build_registry
      alpha = registry.open(game: "alpha", country: "POGO", password: "secret", deity: true)
      beta = registry.open(game: "beta", country: "POGO", password: "secret", deity: true)

      expect(alpha.id).not_to eq(beta.id)
      expect(alpha).to be_deity
      expect(beta).to be_deity

      # Closing one does not disturb the other.
      registry.close(alpha.id)
      expect(registry.find(beta.id)).to eq(beta)
    end

    # R-12
    it "drops the endpoint cache when a connection fails" do
      failures = []
      registry = described_class.new(
        connect: lambda { |game|
          failures << game
          raise Errno::ECONNREFUSED, "connection refused"
        },
        handler_for: ->(_entry) { RecordingHandler.new },
        connect_failed: ->(game) { failures << "dropped:#{game}" }
      )

      expect { registry.open(game: "alpha", country: "1", password: "secret") }
        .to raise_error(Errno::ECONNREFUSED)
      expect(failures).to include("dropped:alpha")
    end
  end

  describe "#find" do
    it "raises for a session this process does not hold" do
      expect { build_registry.find("nope") }.to raise_error(Empire::UnknownSession)
    end
  end

  describe "#send_line" do
    it "passes input to the right session" do
      registry = build_registry
      entry = registry.open(game: "alpha", country: "1", password: "secret")
      wait_until { entry.session.idle? }
      registry.send_line(entry.id, "version")

      expect(connections.last.sent).to include("version")
    end
  end

  describe "#close" do
    # R-9
    it "forgets the session" do
      registry = build_registry
      entry = registry.open(game: "alpha", country: "1", password: "secret")
      wait_until { entry.session.idle? }
      registry.close(entry.id)

      expect(registry.entries).to be_empty
    end

    it "says goodbye rather than dropping the socket" do
      registry = build_registry
      entry = registry.open(game: "alpha", country: "1", password: "secret")
      wait_until { entry.session.idle? }
      registry.close(entry.id)

      expect(connections.last.sent).to include("ctld")
    end
  end

  describe "#close_all" do
    it "closes every session and tells each one's handler the notice" do
      registry = build_registry
      alpha = registry.open(game: "alpha", country: "1", password: "secret")
      beta = registry.open(game: "beta", country: "2", password: "secret")
      wait_until { alpha.session.idle? && beta.session.idle? }
      registry.close_all(notice: Empire::Registry::RESTART_NOTICE)

      expect(registry.entries).to be_empty
      expect(handler_for(alpha).closures).to eq([ Empire::Registry::RESTART_NOTICE ])
      expect(handler_for(beta).closures).to eq([ Empire::Registry::RESTART_NOTICE ])
    end
  end

  describe "the reading thread" do
    # R-9
    it "forgets a session whose server hangs up" do
      registry = build_registry(block_at_end: false)
      registry.open(game: "alpha", country: "1", password: "secret")

      expect(wait_until { registry.entries.empty? }).to be_truthy
    end
  end

  # R-10
  describe "the keepalive" do
    # max_idle would otherwise close a session nobody is typing into, which for
    # a parked session means losing the push that is the whole point of it.
    it "pokes an idle session with a command that costs nothing and shows nothing" do
      registry = described_class.new(
        connect: lambda { |_game|
          ScriptedConnection.new([ ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640" ],
                                 block_at_end: true)
            .tap { |connection| connections << connection }
        },
        handler_for: lambda { |entry|
          RecordingHandler.new.tap { |handler| handlers << [ entry, handler ] }
        },
        keepalive_interval: 0.01
      )
      entry = registry.open(game: "alpha", country: "1", password: "secret")
      wait_until { entry.session.idle? }
      handler_for(entry).batches.clear
      registry.start_keepalive

      expect(wait_until { connections.last.sent.include?("version") }).to be_truthy
      expect(handler_for(entry).batches).to be_empty
      registry.stop_keepalive
    end
  end
end
