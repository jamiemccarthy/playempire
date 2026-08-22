require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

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
  end

  describe "what it lets through" do
    it "forwards an abbreviation too short to reach any of them" do
      # The server answers "Command "c" is ambiguous" itself.
      expect(reaches_server?("c")).to be(true)
      expect(reaches_server?("pla")).to be(true)
    end

    it "forwards other commands that merely start the same way" do
      %w[census capital collect coastwatch plane].each do |line|
        expect(reaches_server?(line)).to be(true), "#{line} was wrongly caught"
      end
    end
  end

  # A deity `edit` on a country can print an Empire password: with no key it
  # dumps the whole nation record, whose "Representative <r>" field is the
  # password, and with the `r` key it names both the old value and the new one.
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

    it "leaves edits of other things alone" do
      expect([ "edit l 1,1 s m", "edit s 3 x 4" ].map { |line| silenced?(line) })
        .to all(be(false))
    end

    it "does not catch a different command that merely starts with those letters" do
      expect(silenced?("editor c 1 r x")).to be(false)
    end
  end
end
