require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

RSpec.describe Empire::Map do
  def fixture(name)
    File.read(File.expand_path("../fixtures/empire/#{name}", __dir__))
  end

  # R-15
  describe ".parse" do
    it "reads a windowed player map, including the two highlighted capitals" do
      cells = described_class.parse(fixture("player-map-window.txt"))

      expect(cells.size).to eq(41)
      expect(cells).to include({ x: 0, y: 0, char: "c", mine: true }, { x: 2, y: 0, char: "c", mine: true })
    end

    it "reads a bmap the same way, but never highlighted" do
      cells = described_class.parse(fixture("player-bmap-window.txt"))

      expect(cells.size).to eq(41)
      expect(cells).to include({ x: 0, y: 0, char: "c", mine: false })
      expect(cells).to all(include(mine: false))
    end

    it "omits blank cells rather than returning them with a nil or space char" do
      cells = described_class.parse(fixture("player-map-window.txt"))

      expect(cells.map { |cell| cell[:char] }).not_to include(" ", nil)
    end

    it "resolves x for a two-digit magnitude on both sides of a full-world dump" do
      cells = described_class.parse(fixture("player-map-world.txt"))

      expect(cells).to include({ x: -6, y: 0, char: ".", mine: false })
      expect(cells).to include({ x: 8, y: 0, char: ".", mine: false })
    end

    it "matches a deity's xdump of the identical window, sector for sector" do
      catalog = Empire::Xdump::Catalog.new { |command| FixtureXdumpRunner.new.call(command) }
      decoder = Empire::Xdump::Decoder.new(catalog)
      xdump_fixture = ->(name) { File.read(File.expand_path("../fixtures/empire/xdump/#{name}", __dir__)) }

      sects = decoder.decode("sect", Empire::Xdump::Parser.parse(xdump_fixture.call("deity_sect_window.txt")))
      sect_chrs = decoder.decode("sect-chr", Empire::Xdump::Parser.parse(xdump_fixture.call("sect_chr.txt")))
      mnem_by_uid = sect_chrs.to_h { |record| [ record[:uid], record[:mnem] ] }

      cells = described_class.parse(fixture("deity-map-window.txt")).to_h { |cell| [ [ cell[:x], cell[:y] ], cell[:char] ] }

      expect(cells.size).to eq(sects.size)
      sects.each do |sect|
        expect(cells[[ sect[:xloc], sect[:yloc] ]]).to eq(mnem_by_uid.fetch(sect[:des])),
          "sector at (#{sect[:xloc]}, #{sect[:yloc]})"
      end
    end

    it "returns nothing for output with no data rows" do
      expect(described_class.parse("")).to eq([])
    end
  end

  # R-15
  describe ".column_x_values" do
    def column_x_values(tens, units) = described_class.send(:column_x_values, tens, units, 0, tens.length)

    it "reads a negative single digit off its dash" do
      expect(column_x_values("--", "21")).to eq([ -2, -1 ])
    end

    it "anchors on the zero column when the window straddles it" do
      expect(column_x_values("-001", "1012")).to eq([ -1, 0, 1, 2 ])
    end

    it "falls back to the direction between the first two columns when no anchor exists" do
      expect(column_x_values("11", "01")).to eq([ 10, 11 ]) # positive: magnitude rising, 10 then 11
      expect(column_x_values("11", "98")).to eq([ -19, -18 ]) # negative: magnitude falling, 19 then 18
    end

    it "raises when a single-column header without a dash or zero cannot be resolved" do
      expect { column_x_values("1", "5") }.to raise_error(Empire::Map::AmbiguousHeader)
    end

    it "raises when adjacent columns are not consecutive" do
      expect { column_x_values("11", "05") }.to raise_error(Empire::Map::AmbiguousHeader)
    end
  end

  describe ".legend" do
    it "maps sect-chr's mnemonic character to its type name" do
      catalog = Empire::Xdump::Catalog.new { |command| FixtureXdumpRunner.new.call(command) }
      decoder = Empire::Xdump::Decoder.new(catalog)
      dump = Empire::Xdump::Parser.parse(
        File.read(File.expand_path("../fixtures/empire/xdump/sect_chr.txt", __dir__))
      )

      legend = described_class.legend(decoder.decode("sect-chr", dump))

      expect(legend).to include("c" => "capital", "." => "sea", "\\" => "wasteland")
    end
  end

  describe ".raw_text" do
    it "round-trips a batch's already-decoded runs back to what .parse gets from the raw fixture" do
      raw = fixture("player-map-window.txt")
      batch = { lines: raw.each_line(chomp: true).map { |line| { kind: :data, runs: Empire::Protocol.decode_text(line) } } }

      expect(described_class.parse(described_class.raw_text(batch))).to eq(described_class.parse(raw))
    end
  end
end
