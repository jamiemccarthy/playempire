require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

RSpec.describe Empire::SectorMapView do
  def xdump_fixture(name)
    File.read(File.expand_path("../fixtures/empire/xdump/#{name}", __dir__))
  end

  def map_fixture(name)
    File.read(File.expand_path("../fixtures/empire/#{name}", __dir__))
  end

  # What a live Session#run batch looks like once the gateway has decoded it:
  # one {kind:, runs:} line per line of text, the shape Xdump.raw_text and
  # Map.raw_text both expect.
  def batch_for(raw_text)
    lines = raw_text.each_line(chomp: true).map { |line|
      { kind: :data, runs: Empire::Protocol.decode_text(line) }
    }
    { lines: lines, prompt: { type: :command, minutes: 30, btus: 500 }, discarded: nil }
  end

  # A plain constant here would be a bug: Ruby assigns `FOO = ...` inside a
  # `describe` block to the top-level `Object::FOO`, lexically, not to the
  # example group — so a same-named constant in another spec file would
  # silently win depending on load order. A method scopes it to this group.
  def routes
    FixtureXdumpRunner::ROUTES.merge(
      "xdump sect *" => "player_sect_window.txt",
      "xdump sect-chr *" => "sect_chr.txt"
    )
  end

  let(:session) { instance_double(Empire::Session) }

  before do
    allow(session).to receive(:run) do |command|
      case command
      when "map *" then batch_for(map_fixture("player-map-world.txt"))
      when "bmap *" then batch_for(map_fixture("player-bmap-window.txt"))
      else
        file = routes.fetch(command) { raise "no fixture routed for #{command.inspect}" }
        batch_for(xdump_fixture(file))
      end
    end
  end

  describe ".fetch" do
    it "gathers xdump sect, sect-chr, map and bmap over the session and composites them" do
      cells = described_class.fetch(session)
      by_xy = cells.to_h { |cell| [ [ cell[:x], cell[:y] ], cell ] }

      capital = by_xy[[ 0, 0 ]]
      expect(capital[:tier]).to eq(:owned)
      expect(capital[:char]).to eq("c")
      expect(capital[:sect][:civil]).to eq(1000)

      other_capital = by_xy[[ 2, 0 ]]
      expect(other_capital[:tier]).to eq(:owned)

      sighted_only = by_xy.reject { |xy, _| xy == [ 0, 0 ] || xy == [ 2, 0 ] }
      expect(sighted_only).not_to be_empty
      expect(sighted_only.values).to all(include(tier: :sighted, sect: nil))
    end
  end

  # R-17
  describe "a country that has not broken sanctuary" do
    # The server denies `xdump sect` outright rather than answering with an
    # XDUMP header, so this has to be recognised before Parser.parse ever
    # runs — see SectorMapView.decode.
    it "raises SanctuaryBlocked instead of letting the parser fail on plain prose" do
      allow(session).to receive(:run).with("xdump sect *")
        .and_return(batch_for("Access to table sect denied\ncommand failed"))

      expect { described_class.fetch(session) }.to raise_error(Empire::SanctuaryBlocked)
      # Fails on the first call, before ever running `map` or `bmap` — which
      # would otherwise mutate state for no reason.
      expect(session).not_to have_received(:run).with("map *")
    end

    it "raises SanctuaryBlocked when map itself is not yet a legal command" do
      allow(session).to receive(:run).with("xdump sect *")
        .and_return(batch_for(xdump_fixture("player_sect_window.txt")))
      allow(session).to receive(:run).with("xdump sect-chr *")
        .and_return(batch_for(xdump_fixture("sect_chr.txt")))
      allow(session).to receive(:run).with("map *")
        .and_return(batch_for(%("map" is not a legal command\nTry "list of commands" or "info")))

      expect { described_class.fetch(session) }.to raise_error(Empire::SanctuaryBlocked)
    end
  end
end
