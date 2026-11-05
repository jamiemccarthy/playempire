require "time"
require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

# The gateway records each player command, redacted and in order, and hands it
# to the handler paired with the output batch that command produced. Process-
# internal `run` reads, keepalives, password-bearing edits, and answers to a
# running command's questions are all kept out.
# R-37
RSpec.describe "command journal recording" do
  let(:handler) { RecordingHandler.new }
  let(:response) { ->(line) { [ "1 #{line} replied", "6 0 640" ] } }

  def build_session(connection, interceptions: Empire::Interceptions::DEFAULT, silences: Empire::Interceptions::SILENCES)
    Empire::Session.new(
      connection: connection,
      country: "POGO",
      password: "secret-password",
      handler: handler,
      interceptions: interceptions,
      silences: silences
    )
  end

  # A logged-in session at an idle command prompt, handler cleared so the first
  # prompt's (journal-less) delivery does not get in the way.
  def at_prompt(replies: {}, default: [])
    connection = ReactiveConnection.new(
      ScriptedConnection::SUCCESSFUL_LOGIN + [ "6 0 640" ],
      replies: replies, default: default
    )
    session = build_session(connection)
    session.login
    session.poll # the first "6 0 640" -> awaiting :command
    handler.batches.clear
    [ session, connection ]
  end

  # Send `line`, then poll to the next command prompt. Returns the batch that
  # settles there, or nil if the line's output was discarded.
  def settle(session, line, silent: false)
    session.send_line(line, silent: silent)
    session.poll while session.awaiting != :command
    handler.batches.last
  end

  # A gateway restart starts every count at 0 again, and Rails keeps the
  # first record it gets for a (game, country, sequence), so a reused number
  # would drop the new command.
  describe "continuing a country's journal" do
    it "numbers the next command after the sequence it is given, and never counts down" do
      session, = at_prompt(replies: {
        "census" => [ "1 You own 10 sectors", "6 0 640" ],
        "budget" => [ "1 Sector building", "6 0 639" ]
      })
      session.continue_journal_after(41)
      settle(session, "census")
      session.continue_journal_after(10)
      settle(session, "budget")

      expect(handler.batches.filter_map { |b| b[:journal]&.dig(:sequence) }).to eq([ 42, 43 ])
    end
  end

  describe "a forwarded command" do
    it "ships the redacted command, in order, paired with its output" do
      session, = at_prompt(replies: {
        "move 5 5" => [ "1 1000 1000", "6 0 640" ],
        "census" => [ "1 You own 10 sectors", "6 0 640" ]
      })
      settle(session, "move 5 5")
      settle(session, "census")

      commands = handler.batches.filter_map { |b| b[:journal] }

      expect(commands.map { |c| c[:sequence] }).to eq([ 1, 2 ])
      expect(commands.map { |c| c[:command] }).to eq([ "move 5 5", "census" ])
      expect(commands.first[:issued_at]).to be_a(Time)
      expect(commands.first[:intercepted]).to be_nil

      # The journal rides the command's own terminal batch — the one whose
      # output is what that command produced.
      last = handler.batches.last
      expect(last[:journal][:command]).to eq("census")
      expect(last[:lines].first[:runs].first[:text]).to eq("You own 10 sectors")
    end
  end

  describe "exclusions" do
    it "keeps a keepalive out entirely" do
      session, = at_prompt(replies: { "version" => [ "1 ok", "6 0 640" ] })

      settle(session, "version", silent: true)

      expect(handler.batches).to be_empty
    end

    it "keeps a password-bearing country edit out entirely" do
      session, = at_prompt(replies: { "edit c 1 r secret" => [ "1 ok", "6 0 640" ] })

      settle(session, "edit c 1 r secret")

      expect(handler.batches).to be_empty
    end

    it "redacts a password that appears in a country-add command" do
      session, = at_prompt(replies: { "add 2 Foo super-secret pw" => [ "1 accepted", "6 0 640" ] })

      settle(session, "add 2 Foo super-secret pw")

      journal = handler.batches.last[:journal]
      expect(journal[:command]).to eq("add 2 Foo <password> pw")
      expect(journal[:command]).not_to include("super-secret")
    end

    it "does not journal a synchronous internal read through #run" do
      connection = ReactiveConnection.new(
        ScriptedConnection::SUCCESSFUL_LOGIN + [ "6 0 640" ],
        replies: { "xdump game" => [ "1 turn 5", "6 0 640" ] }
      )
      session = build_session(connection)
      session.login
      session.poll
      handler.batches.clear
      reader = Thread.new { loop { break unless session.poll } }

      batch = session.run("xdump game")
    ensure
      reader&.kill
      session&.close

      expect(batch[:journal]).to be_nil
      expect(handler.batches).to be_empty
    end

    it "does not journal the answer to a running command's question" do
      # `designate` asks a question (an argument prompt), the player answers
      # with the unit, and the command settles when the unit and prompt land.
      # (`read` would be the obvious example but it is intercepted now, and an
      # intercepted command answers itself without ever asking.)
      session, = at_prompt(replies: {
        "designate" => [ "4 Which? " ],
        "5" => [ "1 the secret message", "6 0 640" ]
      })

      session.send_line("designate")
      session.poll # the argument prompt -> awaiting :argument
      session.send_line("5") # the answer, typed at an argument prompt
      session.poll while session.awaiting != :command

      journals = handler.batches.filter_map { |b| b[:journal] }

      # Only the parent command is journaled, once, with the answer folded into
      # its output — the answer line itself is not a command of its own.
      expect(journals.map { |c| c[:command] }).to eq([ "designate" ])
      expect(journals.first[:sequence]).to eq(1)
    end
  end

  describe "an intercepted command" do
    it "is journaled as intercepted, keeping the sequence contiguous" do
      session, = at_prompt(replies: { "move 3 4" => [ "1 ok", "6 0 640" ] })

      settle(session, "move 3 4")
      session.send_line("country") # answered locally, no server round trip

      journals = handler.batches.filter_map { |b| b[:journal] }
      expect(journals.map { |c| c[:command] }).to eq([ "move 3 4", "country" ])
      expect(journals.map { |c| c[:sequence] }).to eq([ 1, 2 ])
      expect(journals.last[:intercepted]).to be(true)
    end
  end
end
