require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"
require_relative "../../lib/empire_commands/prefix_resolver"

RSpec.describe Empire::Interceptions do
  let(:handler) { RecordingHandler.new }

  def at_command_prompt
    connection = ScriptedConnection.new(ScriptedConnection::SUCCESSFUL_LOGIN, "6 0 640")
    session = Empire::Session.new(
      connection: connection, country: "Freedonia", password: "secret",
      handler: handler, interceptions: described_class::DEFAULT
    )
    session.login
    session.poll
    handler.batches.clear
    [ session, connection ]
  end

  def reaches_server?(line)
    session, connection = at_command_prompt
    before = connection.sent.size
    session.send_line(line)
    connection.sent.size > before
  end

  # These are the shortest forms a 4.4.1 server resolves to each command,
  # checked against a running one. Anything shorter it calls ambiguous.
  # R-5
  describe "the commands it catches" do
    it "catches every abbreviation of players the server would accept" do
      %w[play playe player players PLAYERS].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    it "catches every abbreviation of country the server would accept" do
      %w[cou coun count countr country].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    # Not cosmetic like the other two: `change` rewrites the country name the
    # gateway logs in with, or the password it authenticates with. Either would
    # lock the country out of the web client.
    it "catches every abbreviation of change the server would accept" do
      %w[ch cha chan chang change].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    it "catches them with their arguments attached" do
      expect(reaches_server?("change country Sylvania")).to be(false)
      expect(reaches_server?("country 1..5")).to be(false)
    end

    it "catches every abbreviation of info the server would accept" do
      %w[in inf info INFO].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
      expect(reaches_server?("info move")).to be(false)
    end

    it "catches every abbreviation of help the server would accept" do
      %w[hel help].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
      expect(reaches_server?("help move")).to be(false)
    end

    # Empire's own help files list the ship type the game leaves out (D-84).
    it "catches every abbreviation of apropos the server would accept, and points to the manual's search" do
      %w[ap apr apropos APROPOS].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
      expect(reaches_server?("apropos ship 20")).to be(false)

      answer = described_class::INFO.find { |interception| interception.command == "apropos" }.respond.call("apropos ship")
      expect(answer.join(" ")).to include("search the manual")
    end

    it "answers info with a message pointing to the help pane" do
      expect(described_class::INFO[0].respond.call("info move"))
        .to be_any { |t| t.include?("help pane") }
    end

    it "answers info with no topic" do
      expect(described_class::INFO[0].respond.call("info"))
        .to be_any { |t| t.include?("topic") }
    end

    it "catches every abbreviation of telegram the server would accept" do
      %w[tel tele teleg telegram TELEGRAM].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    it "catches every abbreviation of announce the server would accept" do
      %w[ann anno annou announce].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    it "catches every abbreviation of flash the server would accept" do
      %w[fla flas flash].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    it "catches every abbreviation of wall the server would accept" do
      %w[wa wal wall].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    it "catches every abbreviation of pray the server would accept" do
      %w[pra pray].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    it "catches every abbreviation of wire the server would accept" do
      %w[wir wire].each do |line|
        expect(reaches_server?(line)).to be(false), "#{line} reached the server"
      end
    end

    it "catches the communication commands with their arguments attached" do
      expect(reaches_server?("telegram Freedonia hello")).to be(false)
      expect(reaches_server?("announce dinner is ready")).to be(false)
    end

    it "answers each communication command with where the capability went" do
      described_class::COMMUNICATION.reject { |interception| interception.command == "pray" }.each do |interception|
        expect(interception.respond.call(interception.command))
          .to be_any { |t| t.include?("Messages pane") }
      end
    end

    it "says first that a command that would have sent something wasn't sent" do
      described_class::COMMUNICATION.reject { |interception| interception.command == "wire" }.each do |interception|
        expect(interception.respond.call("#{interception.command} Freedonia hello").first)
          .to start_with("Not sent."), "#{interception.command} doesn't say it wasn't sent"
      end
    end
  end

  # R-5
  describe "what it lets through" do
    # Empire's mailbox holds only the notices Empire writes, once players'
    # telegrams go through Rails (D-40).
    it "forwards read, which shows Empire's own notices" do
      %w[read READ].each do |line|
        expect(reaches_server?(line)).to be(true), "#{line} was intercepted"
      end
    end

    it "forwards an abbreviation too short to reach any of them" do
      # The server answers "Command "c" is ambiguous" itself.
      expect(reaches_server?("c")).to be(true)
      expect(reaches_server?("pla")).to be(true)
      expect(reaches_server?("i")).to be(true)
      expect(reaches_server?("he")).to be(true)
    end

    it "uses the shortest abbreviation Empire resolves to each command, and no shorter" do
      intercepted = described_class::DEFAULT
      expect(intercepted).not_to be_empty

      intercepted.each do |interception|
        expect(interception.minimum_abbreviation)
          .to eq(EmpireCommands::PrefixResolver.minimum_abbreviation(interception.command)),
              interception.command
      end
    end

    it "forwards other commands that merely start the same way" do
      %w[census capital collect coastwatch plane reject].each do |line|
        expect(reaches_server?(line)).to be(true), "#{line} was wrongly caught"
      end
    end

    it "forwards a spelling too short to reach any communication command" do
      %w[t a f w p r].each do |line|
        expect(reaches_server?(line)).to be(true), "#{line} was wrongly caught"
      end
    end
  end

  # A deity `edit` on a country can print an Empire password: with no key it
  # dumps the whole nation record, whose "Representative <r>" field is the
  # password, and with the `r` key it names both the old value and the new one.
  # R-6
  describe "the output it throws away" do
    def silenced?(line) = described_class::SILENCES.any? { |s| s.matches.call(line) }

    it "silences a country edit that sets the representative" do
      expect(silenced?("edit c 1 r hunter2")).to be(true)
    end

    it "silences a country edit with no key, which prints the whole record" do
      expect(silenced?("edit c 1")).to be(true)
    end

    it "silences the r key wherever it appears among several" do
      expect(silenced?("edit c 1 b 640 r hunter2")).to be(true)
    end

    it "silences every abbreviation of edit the server accepts" do
      expect(%w[ed edi edit EDIT].map { |word| silenced?("#{word} c 1 r x") }).to all(be(true))
    end

    it "leaves a country edit alone when it sets something printable" do
      expect([ "edit c 1 s 4", "edit c 1 b 640" ].map { |line| silenced?(line) })
        .to all(be(false))
    end

    it "reads a quoted country name as one value, even one holding the word r" do
      expect(silenced?(%(edit c 1 n "Big R Land"))).to be(false)
    end

    it "leaves edits of other things alone" do
      expect([ "edit l 1,1 s m", "edit s 3 x 4" ].map { |line| silenced?(line) })
        .to all(be(false))
    end

    it "does not catch a different command that merely starts with those letters" do
      expect(silenced?("editor c 1 r x")).to be(false)
    end
  end

  # R-7
  describe "what a trace may show of a line" do
    it "keeps the login password out" do
      expect(described_class.redact("pass hunter2")).to eq("pass <password>")
    end

    it "keeps the password out of the line that creates a country" do
      expect(described_class.redact("add 3 Freedonia s3cret p"))
        .to eq("add 3 Freedonia <password> p")
      expect(described_class.redact(%(add 3 "New Freedonia" s3cret p)))
        .to eq(%(add 3 "New Freedonia" <password> p))
    end

    it "reads a quoted country name as one argument of a country edit" do
      expect(described_class.redact(%(edit c 3 n "Big R Land" r s3cret)))
        .to eq(%(edit c 3 n "Big R Land" r <password>))
    end

    it "keeps the password out of a country edit, wherever the key sits" do
      expect(described_class.redact("edit c 3 r s3cret")).to eq("edit c 3 r <password>")
      expect(described_class.redact("edit c 3 s 2 r s3cret b 640"))
        .to eq("edit c 3 s 2 r <password> b 640")
      expect(described_class.redact("ed c 3 r s3cret")).to eq("ed c 3 r <password>")
    end

    it "leaves a country edit that sets no password alone" do
      expect(described_class.redact("edit c 3 s 2")).to eq("edit c 3 s 2")
    end

    it "leaves an ordinary command alone" do
      expect(described_class.redact("map 0,0")).to eq("map 0,0")
      expect(described_class.redact("coun Freedonia")).to eq("coun Freedonia")
    end
  end
end
