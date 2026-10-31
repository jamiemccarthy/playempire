require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

RSpec.describe Empire::NewsView do
  def xdump_fixture(name)
    File.read(File.expand_path("../fixtures/empire/xdump/#{name}", __dir__))
  end

  def batch_for(raw_text)
    lines = raw_text.each_line(chomp: true).map { |line|
      { kind: :data, runs: Empire::Protocol.decode_text(line) }
    }
    { lines: lines, prompt: { type: :command, minutes: 30, btus: 500 }, discarded: nil }
  end

  # Captured from a real game on 2026-10-31, as country 2 after both countries
  # broke sanctuary and country 1 declared war on it; the meta
  # fixtures are captured from the dev server. The headlines are made up, in
  # the layout of Empire's (D-2).
  def routes
    FixtureXdumpRunner::ROUTES.merge(
      "xdump meta news" => "meta_news.txt",
      "xdump news *" => "news.txt",
      "xdump meta news-chr" => "meta_news_chr.txt",
      "xdump news-chr *" => "news_chr.txt",
      "xdump meta page-headings" => "meta_page_headings.txt",
      "xdump page-headings *" => "page_headings.txt"
    )
  end

  let(:session) { instance_double(Empire::Session) }

  before do
    allow(session).to receive(:run) do |command|
      batch_for(xdump_fixture(routes.fetch(command) { raise "no fixture routed for #{command.inspect}" }))
    end
  end

  describe ".fetch" do
    it "returns each news item with the wording of its action" do
      items = described_class.fetch(session)

      expect(items.size).to eq(3)
      expect(items.first).to include(actor: 1, action: 15, victim: 0, times: 1, duration: 0, time: 1_793_468_256)
      expect(items.first[:story]).to eq([ "opens its borders", "is open to visitors" ])
      expect(items.last).to include(actor: 1, action: 28, victim: 2, times: 1)
      expect(items.last[:story]).to eq([ "quarrels with %s", "is no friend of %s" ])
    end

    it "returns nothing when there is no news" do
      allow(session).to receive(:run).with("xdump news *")
        .and_return(batch_for("XDUMP news 1792549942\n/0\n"))

      expect(described_class.fetch(session)).to eq([])
    end

    it "raises SanctuaryBlocked when the table is refused" do
      allow(session).to receive(:run).with("xdump news *")
        .and_return(batch_for("Access to table news denied"))

      expect { described_class.fetch(session) }.to raise_error(Empire::SanctuaryBlocked)
    end
  end
end
