require "tempfile"
require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

RSpec.describe Empire::Session do
  let(:handler) { RecordingHandler.new }

  def build_session(connection, batch_files: {}, country: "POGO")
    described_class.new(
      connection: connection,
      country: country,
      password: "secret-password",
      handler: handler,
      batch_files: batch_files
    )
  end

  def logged_in(*extra_lines, batch_files: {})
    connection = ScriptedConnection.new(ScriptedConnection::SUCCESSFUL_LOGIN, extra_lines)
    session = build_session(connection, batch_files: batch_files)
    session.login
    [ session, connection ]
  end

  describe "#login" do
    it "reaches the playing phase" do
      session, = logged_in

      expect(session.phase).to eq(:playing)
    end

    it "returns the server's greeting" do
      session, = logged_in

      expect(session.greeting).to eq("Empire server ready")
    end

    it "negotiates UTF-8 before it starts playing" do
      _session, connection = logged_in

      expect(connection.sent.index("options utf-8")).to be < connection.sent.index("play")
    end

    # R-1
    it "sends the login commands the protocol expects" do
      _session, connection = logged_in

      expect(connection.sent).to eq([
        "client empgw/0.1",
        "options utf-8",
        %(coun "POGO"),
        "pass secret-password",
        "play"
      ])
    end

    # R-1
    it "never sends a country name holding a double quote" do
      connection = ScriptedConnection.new(ScriptedConnection::SUCCESSFUL_LOGIN)

      expect { build_session(connection, country: %(Free" r x)).login }
        .to raise_error(Empire::LoginError, /double quote/)
      expect(connection.sent.grep(/\Acoun/)).to be_empty
    end

    # R-1
    it "raises when the country is not recognised" do
      connection = ScriptedConnection.new(
        "2 Empire server ready",
        "0 talking to empgw/0.1",
        "0 Accepted",
        "a country Freedonia does not exist"
      )

      expect { build_session(connection).login }
        .to raise_error(Empire::LoginError, /country name rejected/)
    end

    # R-1
    it "raises when the password is refused" do
      connection = ScriptedConnection.new(
        "2 Empire server ready",
        "0 talking to empgw/0.1",
        "0 Accepted",
        "0 country name POGO",
        "a password bad, logging entry"
      )

      expect { build_session(connection).login }
        .to raise_error(Empire::LoginError, /password rejected/)
    end

    # R-78
    it "keeps the password out of the failure message" do
      connection = ScriptedConnection.new(
        "2 Empire server ready",
        "0 talking to empgw/0.1",
        "0 Accepted",
        "0 country name POGO",
        "a password bad, logging entry"
      )

      expect { build_session(connection).login }
        .to raise_error(Empire::LoginError) { |error|
          expect(error.message).not_to include("secret-password")
        }
    end

    it "refuses a protocol version it does not understand" do
      connection = ScriptedConnection.new(ScriptedConnection::SUCCESSFUL_LOGIN[0..4], "2 3")

      expect { build_session(connection).login }
        .to raise_error(Empire::LoginError, /protocol version/)
    end

    it "raises when the server hangs up mid-handshake" do
      connection = ScriptedConnection.new("2 Empire server ready")

      expect { build_session(connection).login }
        .to raise_error(Empire::LoginError, /closed the connection/)
    end
  end

  describe "#poll" do
    # R-3
    it "holds output back until the server prompts, then delivers it in one batch" do
      session, = logged_in(
        "1 Wolfpack Empire 4.4.1",
        "1 ",
        "6 0 640"
      )

      session.poll
      expect(handler.batches).to be_empty

      session.poll
      expect(handler.batches).to be_empty

      session.poll
      expect(handler.batches.size).to eq(1)
      expect(handler.batches.first[:lines].size).to eq(2)
    end

    # R-3
    it "reports the BTUs left with the command prompt" do
      session, = logged_in("6 3 512")
      session.poll

      expect(handler.batches.first[:prompt])
        .to eq({ type: :command, minutes: 3, btus: 512 })
    end

    # R-3
    it "delivers a batch at an argument prompt and reports what was asked" do
      session, = logged_in("1 Editing which?", "4 Country #: ")
      2.times { session.poll }

      expect(handler.batches.first[:prompt])
        .to eq({ type: :argument, text: "Country #: ", command: nil })
      expect(session.awaiting).to eq(:argument)
    end

    it "names the running command and keeps its question until the command prompt" do
      connection = ReactiveConnection.new(
        ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640",
        replies: {
          "move c 0,0 10 nnnbh" => [ "1 You can't go there...", "4 <127.0: c 0,0> " ],
          "h" => [ "1 Move aborted", "6 0 640" ]
        }
      )
      session = build_session(connection)
      session.login
      session.poll
      reader = Thread.new { loop { break unless session.poll } }

      session.send_line("move c 0,0 10 nnnbh")
      sleep 0.05

      # Only the command word is kept: the rest of a line can hold a password.
      expect(handler.batches.last[:prompt])
        .to eq({ type: :argument, text: "<127.0: c 0,0> ", command: "move" })
      expect(session.running_command).to eq("move")
      expect(session.question).to eq("<127.0: c 0,0> ")

      session.send_line("h")
      sleep 0.05

      expect(session.running_command).to be_nil
      expect(session.question).to be_nil
    ensure
      session&.close
      reader&.kill
    end

    # R-2
    it "decodes highlighting into runs" do
      session, = logged_in("1 own \x0ec\x0f here", "6 0 640")
      2.times { session.poll }

      expect(handler.batches.first[:lines].first[:runs])
        .to eq([
          { text: "own ", highlight: false },
          { text: "c", highlight: true },
          { text: " here", highlight: false }
        ])
    end

    # R-3
    it "passes an asynchronous message straight through rather than batching it" do
      session, = logged_in("d Freedonia has declared WAR on you")
      session.poll

      expect(handler.flashes).to eq([ "Freedonia has declared WAR on you" ])
      expect(handler.batches).to be_empty
    end

    # R-3
    it "passes a telegram notification straight through" do
      session, = logged_in("e You have a new telegram waiting ...")
      session.poll

      expect(handler.informs).to eq([ "You have a new telegram waiting ..." ])
    end

    it "reports the session ending" do
      session, = logged_in("3 so long...")
      session.poll

      expect(handler.closures).to eq([ "so long..." ])
      expect(session.phase).to eq(:closed)
    end

    it "reports a hang-up's notice instead of the server's goodbye" do
      session, = logged_in("3 so long...")
      session.hang_up(notice: "The site restarted.")
      session.poll
      session.close

      expect(handler.closures).to eq([ "The site restarted." ])
    end

    it "reports a hang-up's notice even when the goodbye never arrives" do
      session, = logged_in
      session.hang_up(notice: "The site restarted.")
      session.close

      expect(handler.closures).to eq([ "The site restarted." ])
    end

    it "returns false once the server closes its end" do
      session, = logged_in

      expect(session.poll).to be(false)
      expect(session.phase).to eq(:closed)
    end

    # R-2
    it "treats an ID it does not know as ordinary output" do
      session, = logged_in("z something a future server sends", "6 0 640")
      2.times { session.poll }

      expect(handler.batches.first[:lines].first[:kind]).to eq(:data)
    end
  end

  describe "refusing what a web client must not do" do
    # R-4
    it "interrupts rather than writing a file when asked to redirect" do
      session, connection = logged_in("8 >/tmp/pwned")
      session.poll

      expect(handler.refusals).to eq([
        { reason: :redir, detail: ">/tmp/pwned",
          text: "Redirecting output is not available in this client." }
      ])
      expect(connection.sent.last).to eq("aborted")
    end

    # R-4
    it "interrupts rather than running a shell command when asked to pipe" do
      session, connection = logged_in("9 |sh -c 'curl evil'")
      session.poll

      expect(handler.refusals.first[:reason]).to eq(:pipe)
      expect(connection.sent.last).to eq("aborted")
    end

    # R-4
    it "refuses a batch file it was not told to hold" do
      session, connection = logged_in("c /usr/local/etc/empire/newcap_script")
      session.poll

      expect(handler.refusals).to eq([
        { reason: :execute, detail: "/usr/local/etc/empire/newcap_script",
          text: "Batch files are not available in this client." }
      ])
      expect(connection.sent.last).to eq("aborted")
    end

    it "streams a batch file it does hold, then signals end of file" do
      file = Tempfile.new("batch")
      file.write("add 1 Freedonia\nnewcap 1 0,0\n")
      file.close

      session, connection = logged_in(
        "c newcap_script",
        batch_files: { "newcap_script" => file.path }
      )
      session.poll

      expect(connection.sent.last(3))
        .to eq([ "add 1 Freedonia", "newcap 1 0,0", "ctld" ])
      expect(handler.refusals).to be_empty
    ensure
      file&.unlink
    end
  end

  describe "#send_line" do
    it "sends a command when the server is at a command prompt" do
      session, connection = logged_in("6 0 640")
      session.poll
      session.send_line("version")

      expect(connection.sent.last).to eq("version")
    end

    # R-4
    it "refuses redirection at a command prompt, where the server would act on it" do
      session, = logged_in("6 0 640")
      session.poll

      expect { session.send_line("version > /tmp/pwned") }
        .to raise_error(Empire::RefusedInput, /redirection/)
    end

    # R-4
    it "refuses `|` starting a word, which the server reads as a pipe" do
      session, = logged_in("6 0 640")
      session.poll

      expect { session.send_line("census * |more") }
        .to raise_error(Empire::RefusedInput, /redirection/)
    end

    # R-4
    it "sends `>` and `|` inside a word, where the server reads them as part of it" do
      session, connection = logged_in("6 0 640")
      session.poll
      session.send_line("resource * ?min>50&fert>10")

      expect(connection.sent.last).to eq("resource * ?min>50&fert>10")
    end

    # R-4
    describe ".redirection?" do
      # The server's own parse() (src/lib/gen/parse.c) decides; these follow it.
      {
        "census * > out" => true,
        "census * >out" => true,
        ">out census" => true,
        "census *\t| more" => true,
        "census * |more" => true,
        "resource * ?min>50" => false,
        "census *|more" => false,
        "census * ?des#c&eff>50" => false,
        "census \"a > b\"" => false,
        "census \"a b\" >out" => true,
        "census \">out\"" => false,
        "census * \"unclosed > out" => false
      }.each do |line, redirects|
        it "#{redirects ? 'finds' : 'finds no'} redirection in #{line.inspect}" do
          expect(Empire::Session.redirection?(line)).to be(redirects)
        end
      end
    end

    # R-4
    it "allows those characters at an argument prompt, where the server does not" do
      session, connection = logged_in("4 Telegram text: ")
      session.poll
      session.send_line("the enemy is at 3,1 -- move > now | fast")

      expect(connection.sent.last).to eq("the enemy is at 3,1 -- move > now | fast")
    end

    # R-4
    it "refuses input containing a line feed, which would inject a second command" do
      session, = logged_in("6 0 640")
      session.poll

      expect { session.send_line("version\nshutdown 0") }
        .to raise_error(Empire::RefusedInput, /single line/)
    end

    # R-4
    it "refuses input containing control characters" do
      session, = logged_in("6 0 640")
      session.poll

      expect { session.send_line("version\x00") }
        .to raise_error(Empire::RefusedInput, /control characters/)
    end

    # R-81
    describe "with the prompt the caller checked the line against" do
      it "sends a command checked at a command prompt" do
        session, connection = logged_in("6 0 640")
        session.poll
        session.send_line("version", expect: { "awaiting" => "command" })

        expect(connection.sent.last).to eq("version")
      end

      it "sends an answer checked against the question still open" do
        session, connection = logged_in("4 Name? ")
        session.poll
        session.send_line("Victory", expect: { "awaiting" => "argument", "question" => "Name? " })

        expect(connection.sent.last).to eq("Victory")
      end

      it "refuses, unsent, a line checked as a command when a question has arrived first" do
        session, connection = logged_in("4 Name? ")
        session.poll

        expect { session.send_line("damn", expect: { "awaiting" => "command" }) }
          .to raise_error(Empire::RefusedInput, /prompt changed/)
        expect(connection.sent).not_to include("damn")
      end

      it "refuses, unsent, an answer checked against a different question" do
        session, connection = logged_in("4 Ship(s)? ")
        session.poll

        expect { session.send_line("12", expect: { "awaiting" => "argument", "question" => "Name? " }) }
          .to raise_error(Empire::RefusedInput, /prompt changed/)
        expect(connection.sent).not_to include("12")
      end

      it "refuses, unsent, an answer when the server is back at a command prompt" do
        session, connection = logged_in("6 0 640")
        session.poll

        expect { session.send_line("announce hi", expect: { "awaiting" => "argument", "question" => "Name? " }) }
          .to raise_error(Empire::RefusedInput, /prompt changed/)
        expect(connection.sent).not_to include("announce hi")
      end
    end

    it "refuses to send anything before the playing phase" do
      connection = ScriptedConnection.new
      session = build_session(connection)

      expect { session.send_line("version") }
        .to raise_error(Empire::RefusedInput, /not in the playing phase/)
    end
  end

  # R-5
  describe "commands the gateway answers itself" do
    # Holding sessions open makes Empire's own idea of who is online useless:
    # every player looks permanently connected and never idle. These two
    # commands are the ones that report it, so the gateway answers them rather
    # than forwarding them.
    let(:presence) do
      [
        Empire::Session::Interception.new(
          command: "players", minimum_abbreviation: 4,
          respond: ->(_line) { [ "two players online" ] }
        ),
        Empire::Session::Interception.new(
          command: "country", minimum_abbreviation: 3,
          respond: ->(_line) { [ "countries go here" ] }
        )
      ]
    end

    def at_command_prompt(interceptions:)
      connection = ScriptedConnection.new(ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640")
      session = described_class.new(
        connection: connection, country: "POGO", password: "secret-password",
        handler: handler, interceptions: interceptions
      )
      session.login
      session.poll
      handler.batches.clear
      [ session, connection ]
    end

    it "answers without sending anything to the server" do
      session, connection = at_command_prompt(interceptions: presence)
      sent_before = connection.sent.size
      session.send_line("players")

      expect(connection.sent.size).to eq(sent_before)
      expect(handler.batches.first[:lines].first[:runs])
        .to eq([ { text: "two players online", highlight: false } ])
    end

    it "leaves the session at the command prompt, since no prompt comes back" do
      session, = at_command_prompt(interceptions: presence)
      session.send_line("players")

      expect(session.awaiting).to eq(:command)
    end

    it "reports the BTUs the server last gave us" do
      session, = at_command_prompt(interceptions: presence)
      session.send_line("players")

      expect(handler.batches.first[:prompt]).to eq({ type: :command, minutes: 0, btus: 640 })
    end

    it "catches the abbreviations the server would accept" do
      %w[play playe player players coun coun countr country].each do |abbreviation|
        session, connection = at_command_prompt(interceptions: presence)
        sent_before = connection.sent.size
        session.send_line(abbreviation)

        expect(connection.sent.size).to eq(sent_before), "#{abbreviation} reached the server"
      end
    end

    it "catches the command with arguments attached" do
      session, connection = at_command_prompt(interceptions: presence)
      sent_before = connection.sent.size
      session.send_line("country 1")

      expect(connection.sent.size).to eq(sent_before)
    end

    it "forwards an abbreviation too short to reach the command, which the server calls ambiguous" do
      session, connection = at_command_prompt(interceptions: presence)
      session.send_line("pla")

      expect(connection.sent.last).to eq("pla")
    end

    it "forwards a different command that merely starts with the same letters" do
      session, connection = at_command_prompt(interceptions: presence)
      session.send_line("census")

      expect(connection.sent.last).to eq("census")
    end
  end

  describe "keeping a parked session alive" do
    # R-10
    it "drops the output of a silent command" do
      session, = logged_in("1 Wolfpack Empire 4.4.1", "6 0 640", "6 0 640")
      session.poll while session.awaiting.nil?
      handler.batches.clear

      session.send_line("version", silent: true)
      session.poll
      session.poll

      expect(handler.batches).to be_empty
    end

    it "still delivers an asynchronous message that arrives during one" do
      session, = logged_in("d Freedonia has declared WAR on you", "6 0 640")
      session.poll while session.awaiting.nil?

      expect(handler.flashes).to eq([ "Freedonia has declared WAR on you" ])
    end

    # R-10
    it "only reports itself idle at a command prompt" do
      session, = logged_in("6 0 640")

      expect(session.idle?).to be(false)
      session.poll
      expect(session.idle?).to be(true)
    end
  end

  # R-8
  describe "one line at a time" do
    it "waits for the server to finish the first line before sending a second, rather than refusing outright" do
      connection = ScriptedConnection.new(
        ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640", "6 0 640", block_at_end: true
      )
      session = build_session(connection)
      session.login
      session.poll # the first "6 0 640" -- server ready for "version"

      session.send_line("version")
      waiting = Thread.new { session.send_line("census") }
      sleep 0.05
      expect(connection.sent.last).to eq("version") # still waiting, not refused

      session.poll # the second "6 0 640" -- as if "version" just finished
      waiting.join(1)

      expect(connection.sent.last(2)).to eq([ "version", "census" ])
    ensure
      waiting&.kill
      session&.close
    end

    it "gives up after wait_timeout if the server never becomes ready for a second line" do
      session, = logged_in("6 0 640")
      session.poll
      session.send_line("version")

      expect { session.send_line("census", wait_timeout: 0.1) }
        .to raise_error(Empire::CommandTimeout, /0.1s/)
    end
  end

  describe "control signals" do
    it "sends the wire word for end of input" do
      session, connection = logged_in
      session.signal_eof

      expect(connection.sent.last).to eq("ctld")
    end

    it "sends the wire word for an interrupt" do
      session, connection = logged_in
      session.signal_interrupt

      expect(connection.sent.last).to eq("aborted")
    end
  end
end
