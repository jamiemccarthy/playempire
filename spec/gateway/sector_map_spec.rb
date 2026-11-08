require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

RSpec.describe Empire::SectorMap do
  def xdump_fixture(name)
    File.read(File.expand_path("../fixtures/empire/xdump/#{name}", __dir__))
  end

  def map_fixture(name)
    File.read(File.expand_path("../fixtures/empire/#{name}", __dir__))
  end

  # R-16
  describe ".composite" do
    it "layers a real player's owned sectors over what they can see and remember" do
      catalog = Empire::Xdump::Catalog.new { |command| FixtureXdumpRunner.new.call(command) }
      decoder = Empire::Xdump::Decoder.new(catalog)
      sects = decoder.decode("sect", Empire::Xdump::Parser.parse(xdump_fixture("player_sect_window.txt")))
      sect_chr = decoder.decode("sect-chr", Empire::Xdump::Parser.parse(xdump_fixture("sect_chr.txt")))
      sighted = Empire::Map.parse(map_fixture("player-map-window.txt"))
      remembered = Empire::Map.parse(map_fixture("player-bmap-window.txt"))

      cells = described_class.composite(sects: sects, sighted: sighted, remembered: remembered, sect_chr: sect_chr)
      by_xy = cells.to_h { |cell| [ [ cell[:x], cell[:y] ], cell ] }

      # This player owns exactly the two capitals xdump reported.
      expect(sects.size).to eq(2)
      capital = by_xy[[ 0, 0 ]]
      expect(capital[:tier]).to eq(:owned)
      expect(capital[:char]).to eq("c")
      expect(capital[:sect][:civil]).to eq(1000)
      # Whether a ship may enter it, from its type's sect-chr row (R-130).
      expect(capital[:nav]).to eq("land")

      other_capital = by_xy[[ 2, 0 ]]
      expect(other_capital[:tier]).to eq(:owned)

      # Everything else this player can currently see is layered in as sighted,
      # not remembered — nothing has changed since the last look here.
      sighted_only = by_xy.reject { |xy, _| xy == [ 0, 0 ] || xy == [ 2, 0 ] }
      expect(sighted_only).not_to be_empty
      expect(sighted_only.values).to all(include(tier: :sighted, sect: nil))

      # No cell was invented or dropped: the union of what the three sources
      # reported, minus overlap, is exactly what came back.
      expect(cells.size).to eq((sighted.map { |c| [ c[:x], c[:y] ] } | remembered.map { |c| [ c[:x], c[:y] ] } |
                                 sects.map { |s| [ s[:xloc], s[:yloc] ] }).size)
    end

    it "prefers sighted over remembered, and owned over both, for the same sector" do
      sect_chr = [ { uid: 5, name: "capital", mnem: "c" } ]
      sects = [ { xloc: 0, yloc: 0, des: 5, civil: 999 } ]
      sighted = [
        { x: 0, y: 0, char: "?", mine: false }, # would be shadowed by the owned record
        { x: 1, y: 0, char: ".", mine: false }  # newly visible, overrides a stale memory below
      ]
      remembered = [
        { x: 1, y: 0, char: "-", mine: false }, # stale — sighted disagrees and should win
        { x: 2, y: 0, char: "^", mine: false }  # not currently sighted at all — memory stands
      ]

      cells = described_class.composite(sects: sects, sighted: sighted, remembered: remembered, sect_chr: sect_chr)
      by_xy = cells.to_h { |cell| [ [ cell[:x], cell[:y] ], cell ] }

      expect(by_xy[[ 0, 0 ]]).to include(tier: :owned, char: "c")
      expect(by_xy[[ 1, 0 ]]).to include(tier: :sighted, char: ".")
      expect(by_xy[[ 2, 0 ]]).to include(tier: :remembered, char: "^")
    end

    it "carries the designation an owned sector takes at the next update" do
      sect_chr = [ { uid: 4, name: "wilderness", mnem: "-" }, { uid: 14, name: "harbor", mnem: "h" } ]
      sects = [ { xloc: 4, yloc: 0, des: 4, newdes: 14 } ]

      cells = described_class.composite(sects: sects, sighted: [], remembered: [], sect_chr: sect_chr)

      expect(cells.first).to include(char: "-", new_char: "h")
    end
  end
end
