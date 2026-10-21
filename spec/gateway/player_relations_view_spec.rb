require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

# relat_player.txt is hand-written: the fixture world's relat table with the
# values a player in contact with countries 1 and 2 but not 3 would be shown,
# which Empire masks as -1 (the decoder returns nil) per src/lib/common/nstreval.c. No live
# player dump was captured.
RSpec.describe Empire::PlayerRelationsView do
  def batch_for(raw_text)
    lines = raw_text.each_line(chomp: true).map { |line|
      { kind: :data, runs: Empire::Protocol.decode_text(line) }
    }
    { lines: lines, prompt: { type: :command, minutes: 30, btus: 500 }, discarded: nil }
  end

  let(:session) { instance_double(Empire::Session) }

  before do
    routes = FixtureXdumpRunner::ROUTES.merge("xdump relat *" => "relat_player.txt")
    allow(session).to receive(:run) do |command|
      file = routes.fetch(command) { raise "no fixture routed for #{command.inspect}" }
      batch_for(File.read(File.join(FixtureXdumpRunner::FIXTURE_DIR, file)))
    end
  end

  # R-101
  describe ".fetch" do
    it "returns the relations Empire shows the player, with masked values as nil" do
      records = described_class.fetch(session)

      expect(records.find { |r| r[:uid] == 1 }[:relations].first(4)).to eq([ "neutral", "neutral", "allied", nil ])
      expect(records.find { |r| r[:uid] == 3 }[:relations].first(4)).to all(be_nil)
    end

    it "asks only for read-only xdump commands on the session it is given" do
      described_class.fetch(session)

      expect(session).to have_received(:run).with("xdump relat *")
      expect(session).to have_received(:run).at_least(:once).with(/\Axdump /)
    end
  end
end
