require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

# The trace is a debugging aid that logs every line a session exchanges with
# the Empire server. Its whole reason for existing is that it can tell which
# lines carry a password and Empire's own journal cannot, so most of what is
# checked here is what it refuses to print.
RSpec.describe Empire::Trace do
  # Collects what would have been logged, so an example can look at it.
  class RecordingLogger
    attr_reader :messages

    def initialize = @messages = []
    def info(message) = @messages << message
    def warn(message) = @messages << message
  end

  let(:logger) { RecordingLogger.new }
  let(:handler) { RecordingHandler.new }
  let(:trace) do
    described_class.new(
      logger: logger, label: "abc123",
      redact: Empire::Interceptions.method(:redact)
    )
  end

  # Everything the trace wrote, with the "trace abc123 " prefix removed.
  def logged = logger.messages.grep(/\Atrace abc123 /).map { |line| line.sub("trace abc123 ", "") }

  def playing(*script, silences: [])
    connection = ScriptedConnection.new(
      ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640", *script, block_at_end: true
    )
    session = Empire::Session.new(
      connection: connection, country: "POGO", password: "hunter2", handler: handler,
      silences: silences, trace: trace
    )
    session.login
    session.poll
    reader = Thread.new { loop { break unless session.poll } }
    [ session, reader ]
  end

  def stop(session, reader)
    session.close
    reader.kill
  end

  describe "the login handshake" do
    # R-7
    it "shows the lines it sends without the password" do
      session, reader = playing

      expect(logged).to include(%(> coun "POGO"), "> pass <password>", "> play")
      expect(logged.join("\n")).not_to include("hunter2")
    ensure
      stop(session, reader)
    end

    it "shows what the server answered" do
      session, reader = playing

      expect(logged).to include("< init Empire server ready", "< cmdok password ok")
    ensure
      stop(session, reader)
    end
  end

  describe "an ordinary command" do
    it "shows the line and the output it produced" do
      session, reader = playing("1 Wolfpack Empire 4.4.1", "6 0 639")

      session.run("version")

      expect(logged).to include("> version", "< data Wolfpack Empire 4.4.1", "< prompt 0 639")
    ensure
      stop(session, reader)
    end

    it "replaces control characters, so highlighting cannot break up the log" do
      session, reader = playing("1 \x0ehighlighted\x0f", "6 0 639")

      session.run("version")

      expect(logged).to include("< data ·highlighted·")
    ensure
      stop(session, reader)
    end
  end

  # R-7
  describe "a command whose output carries a password" do
    let(:silences) { Empire::Interceptions::SILENCES }

    it "redacts the line, and marks each line it held back where it arrived" do
      session, reader = playing(
        "1 Representative     s3cret", "1 changed to n3wpass", "6 0 639", silences: silences
      )

      session.run("edit c 3 r n3wpass")

      expect(logged.last(4)).to eq(
        [ "> edit c 3 r <password>",
          "- 1 line withheld (password)",
          "- 1 line withheld (password)",
          "< prompt 0 639" ]
      )
      expect(logged.join("\n")).not_to include("s3cret", "n3wpass")
    ensure
      stop(session, reader)
    end

    it "withholds an answer typed at the question that command asked" do
      connection = ReactiveConnection.new(
        ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640",
        replies: { "edit c 3 r" => [ "4 New representative? " ],
                   "n3wpass" => [ "1 done", "6 0 639" ] }
      )
      session = Empire::Session.new(
        connection: connection, country: "POGO", password: "hunter2", handler: handler,
        silences: silences, trace: trace
      )
      session.login
      session.poll
      reader = Thread.new { loop { break unless session.poll } }

      session.run("edit c 3 r")
      session.send_line("n3wpass")
      sleep 0.05

      expect(logged.join("\n")).not_to include("n3wpass")
      expect(logged.last(4)).to eq(
        [ "< flush New representative? ",
          "- 1 line withheld (password)",
          "- 1 line withheld (password)",
          "< prompt 0 639" ]
      )
    ensure
      stop(session, reader)
    end
  end

  # R-7
  describe "creating a country" do
    it "redacts the password out of the add line" do
      session, reader = playing("6 0 639")

      session.run("add 3 Freedonia s3cret p")

      expect(logged).to include("> add 3 Freedonia <password> p")
      expect(logged.join("\n")).not_to include("s3cret")
    ensure
      stop(session, reader)
    end
  end

  describe "the keepalive" do
    it "keeps its output out of the trace, since nobody asked for it" do
      session, reader = playing("1 Wolfpack Empire 4.4.1", "6 0 640")

      session.send_line("version", silent: true)
      sleep 0.05

      expect(logged).to include("> version", "- 1 line withheld (requested)")
      expect(logged).not_to include("< data Wolfpack Empire 4.4.1")
    ensure
      stop(session, reader)
    end
  end

  describe "when no trace is configured" do
    it "logs nothing at all" do
      connection = ScriptedConnection.new(ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640")
      session = Empire::Session.new(
        connection: connection, country: "POGO", password: "hunter2", handler: handler
      )
      session.login

      expect(logger.messages).to be_empty
    end
  end
end
