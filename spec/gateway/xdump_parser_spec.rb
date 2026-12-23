require_relative "../../gateway/lib/empire"

# R-14
RSpec.describe Empire::Xdump::Parser do
  def fixture(name)
    File.read(File.expand_path("../fixtures/empire/xdump/#{name}", __dir__))
  end

  it "reads the header, records, and footer of a plain dump" do
    dump = described_class.parse(fixture("nation_flags.txt"))

    expect(dump.table).to eq("nation-flags")
    expect(dump.timestamp).to eq(1787531335)
    expect(dump.records).to eq(
      [ [ 1, "inform" ], [ 2, "flash" ], [ 4, "beep" ], [ 8, "coastwatch" ],
       [ 16, "sonar" ], [ 32, "techlists" ], [ 64, "sacked" ] ]
    )
  end

  it "reads a `meta` dump the same way — the header just carries a different table name" do
    dump = described_class.parse(fixture("meta_country.txt"))

    expect(dump.table).to eq("country")
    expect(dump.records.first).to eq([ "cnum", 1, 0, 0, 8 ])
    expect(dump.records.size).to eq(22)
  end

  it "unescapes octal-escaped bytes in strings, including the backslash itself" do
    dump = described_class.parse(fixture("sect_chr.txt"))

    wasteland = dump.records.find { |record| record[1] == "wasteland" }
    uranium_mine = dump.records.find { |record| record[1] == "uranium mine" }

    expect(wasteland[2]).to eq("\\")
    expect(uranium_mine).not_to be_nil
  end

  it "parses floats in %g form" do
    dump = described_class.parse(fixture("sect_chr.txt"))

    mountain = dump.records.find { |record| record[1] == "mountain" }
    expect(mountain[6]).to eq(3.5)
    expect(mountain[7]).to eq(1.25)
  end

  it "parses a negative integer distinctly from a negative float" do
    dump = described_class.parse(fixture("sect_chr.txt"))

    sea = dump.records.find { |record| record[1] == "sea" }
    expect(sea[4]).to eq(-1) # prd: no product, an intnum field
    expect(sea[6]).to eq(-1.0) # mob0: a flonum field written as -1.00000
  end

  it "raises when the footer's record count does not match" do
    broken = fixture("nation_flags.txt").sub("/7", "/99")

    expect { described_class.parse(broken) }.to raise_error(ArgumentError, /footer says 99/)
  end

  it "handles a table with zero records" do
    empty = "XDUMP empty 123\n/0\n"

    dump = described_class.parse(empty)

    expect(dump.records).to eq([])
  end

  it "ignores a status notice the server tacks on after the footer" do
    # What `status()` (src/lib/player/player.c) appends before the next
    # prompt when the country has an unread telegram waiting.
    with_notice = "#{fixture('nation_flags.txt')}You have a new telegram waiting ...\n"

    dump = described_class.parse(with_notice)

    expect(dump.records.size).to eq(7)
  end
end
