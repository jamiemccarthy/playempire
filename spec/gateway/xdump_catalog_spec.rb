require_relative "../../gateway/lib/empire"
require_relative "support/fixture_xdump_runner"

RSpec.describe Empire::Xdump::Catalog do
  subject(:catalog) { described_class.new { |command| FixtureXdumpRunner.new.call(command) } }

  # R-14
  describe "#tables" do
    it "maps this server's table IDs to names, fetched live rather than hard-coded" do
      expect(catalog.tables[8]).to eq("nat")
      expect(catalog.tables[21]).to eq("sect-chr")
      expect(catalog.tables[38]).to eq("nation-flags")
    end
  end

  # R-14
  describe "#meta" do
    it "decodes each field's type and its referenced table by name" do
      fields = catalog.meta("sect")
      owner = fields.find { |f| f.name == "owner" }
      des = fields.find { |f| f.name == "des" }

      expect(owner.type).to eq("d")
      expect(owner.table_name).to eq("nat")
      expect(des.table_name).to eq("sect-chr")
    end

    it "decodes a bitset field's flags and its symbol table" do
      flags = catalog.meta("country").find { |f| f.name == "flags" }

      expect(flags.bits?).to be(true)
      expect(flags.table_name).to eq("nation-flags")
    end

    it "leaves a field with no table reference unresolved" do
      xloc = catalog.meta("sect").find { |f| f.name == "xloc" }

      expect(xloc.table_id).to be_nil
      expect(xloc.table_name).to be_nil
    end

    it "surfaces the deity-only flag, so a decoder can choose to withhold the field" do
      passwd = catalog.meta("nat").find { |f| f.name == "passwd" }

      expect(passwd.deity_only?).to be(true)
    end
  end

  # R-14
  describe "#symbol_table?" do
    it "is true for a plain value/name lookup table" do
      expect(catalog.symbol_table?("nation-status")).to be(true)
      expect(catalog.symbol_table?("nation-flags")).to be(true)
    end

    it "is false for a table with more than a value and a name" do
      expect(catalog.symbol_table?("sect-chr")).to be(false)
      expect(catalog.symbol_table?("nat")).to be(false)
    end
  end

  # R-14
  describe "#symbols" do
    it "maps value to name" do
      expect(catalog.symbols("nation-status")).to include(3 => "sanctuary", 4 => "active")
    end
  end
end
