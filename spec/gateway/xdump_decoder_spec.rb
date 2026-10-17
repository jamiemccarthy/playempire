require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

RSpec.describe Empire::Xdump::Decoder do
  subject(:decoder) { described_class.new(catalog) }

  let(:catalog) { Empire::Xdump::Catalog.new { |command| FixtureXdumpRunner.new.call(command) } }

  def fixture(name)
    File.read(File.expand_path("../fixtures/empire/xdump/#{name}", __dir__))
  end

  # R-14
  it "decodes scalars, a bitset, and a foreign key left as a raw value, from a real captured dump" do
    dump = Empire::Xdump::Parser.parse(fixture("country.txt"))

    records = decoder.decode("country", dump)

    expect(records.size).to eq(1)
    record = records.first
    expect(record[:cnum]).to eq(0) # references "nat", not a symbol table — left as-is
    expect(record[:ip]).to eq("172.17.0.1")
    expect(record[:userid]).to eq("")
    expect(record[:flags]).to contain_exactly("flash", "beep", "coastwatch", "sonar", "techlists")
    expect(record[:tech]).to eq(0.0)
    expect(record[:btu]).to eq(640)
  end

  # R-14
  it "decodes a real sector dump, leaving its designation as sect-chr's raw key" do
    dump = Empire::Xdump::Parser.parse(fixture("player_sect_window.txt"))

    records = decoder.decode("sect", dump)

    capital = records.find { |r| r[:xloc] == 0 && r[:yloc] == 0 }
    expect(capital[:owner]).to eq(1)
    expect(capital[:des]).to eq(5) # sect-chr id 5 is "capital" — decoder leaves the FK, doesn't chase it
    expect(capital[:effic]).to eq(100)
    expect(capital[:civil]).to eq(1000)
  end

  # R-14
  it "decodes a bitset field whose symbol table has only one bit defined" do
    dump = Empire::Xdump::Parser.parse(fixture("sect_chr.txt"))

    records = decoder.decode("sect-chr", dump)

    mountain = records.find { |r| r[:name] == "mountain" }
    plains = records.find { |r| r[:name] == "plains" }
    expect(mountain[:flags]).to eq([ "deity" ])
    expect(plains[:mnem]).to eq("~")
  end

  # R-14
  it "decodes a symbol-table reference whose raw value is -1 to nil" do
    text = fixture("nat.txt").sub(/^2 3 0 /, "2 -1 0 ")
    dump = Empire::Xdump::Parser.parse(text)

    records = decoder.decode("nat", dump)

    expect(records.find { |r| r[:cnum] == 2 }[:stat]).to be_nil
    expect(records.find { |r| r[:cnum] == 1 }[:stat]).to eq("active")
  end

  # R-78
  it "strips the passwd field from decoded nat records" do
    dump = Empire::Xdump::Parser.parse(fixture("nat.txt"))

    records = decoder.decode("nat", dump)

    expect(records.size).to eq(3)
    records.each do |record|
      expect(record).not_to have_key(:passwd)
    end

    # Other deity-only fields are still present — only passwd is dropped.
    freedonia = records.find { |r| r[:cname] == "Freedonia" }
    expect(freedonia[:btu]).to eq(600)
    expect(freedonia[:money]).to eq(10000)
    expect(freedonia[:tech]).to eq(10.5)
  end
end
