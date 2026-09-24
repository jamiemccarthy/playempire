require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

RSpec.describe Empire::RelationsView do
  def xdump_fixture(name)
    File.read(File.expand_path("../fixtures/empire/xdump/#{name}", __dir__))
  end

  def batch_for(raw_text)
    lines = raw_text.each_line(chomp: true).map { |line|
      { kind: :data, runs: Empire::Protocol.decode_text(line) }
    }
    { lines: lines, prompt: { type: :command, minutes: 30, btus: 500 }, discarded: nil }
  end

  let(:runner) { FixtureXdumpRunner.new }
  let(:session) { instance_double(Empire::Session) }

  before do
    allow(session).to receive(:run) { |command| batch_for(runner.call(command)) }
  end

  def relations_for(uid)
    described_class.fetch(session).find { |record| record[:uid] == uid }[:relations]
  end

  describe ".fetch" do
    it "decodes every relation record the fixture world has" do
      records = described_class.fetch(session)

      expect(records.map { |record| record[:uid] }).to eq([ 1, 2, 3 ])
    end

    it "resolves each relation to its name via the symbol table" do
      expect(relations_for(1)[2]).to eq("allied")
      expect(relations_for(1)[3]).to eq("friendly")
    end

    it "leaves relations to the country itself as whatever is stored, never disguised" do
      # The fixture stores country 1's attitude toward itself as neutral.
      expect(relations_for(1)[1]).to eq("neutral")
    end

    it "decodes a hostile relation" do
      expect(relations_for(2)[3]).to eq("hostile")
    end

    it "drops the leading countries so the caller can find allies by number" do
      expect(relations_for(2).first(4)).to eq([ "neutral", "allied", "neutral", "hostile" ])
    end
  end
end
