require "rails_helper"

RSpec.describe MapsHelper, type: :helper do
  # R-95
  describe "a designation that takes effect at the next update" do
    let(:pending) { { "x" => 4, "y" => 0, "char" => "-", "new_char" => "h", "tier" => "owned", "sect" => { "effic" => 40 } } }
    let(:settled) { { "x" => 0, "y" => 0, "char" => "c", "new_char" => "c", "tier" => "owned", "sect" => { "effic" => 100 } } }

    it "shows beside the current one in the sector table, the tooltip and the panel's data" do
      expect(helper.map_cell_designation_text(pending)).to eq("- → h")
      expect(helper.map_cell_tooltip(pending, 4, 0, food: false)).to include("Des - → h  Eff 40%  Mob 0\nbecomes h at the next update\nCiv")
      expect(helper.map_cell_tooltip(pending, 4, 0, food: false)).not_to include("(→ harbor)")
      expect(JSON.parse(helper.map_cell_sector_json(pending, food: false))["pending_designation"]).to eq("h")
    end

    it "is left out when the sector already has the designation it will keep" do
      expect(helper.map_cell_designation_text(settled)).to eq("c")
      expect(helper.map_cell_tooltip(settled, 0, 0, food: false)).to include("Des c  Eff 100%  Mob 0\n(capital)\nCiv")
      expect(helper.map_cell_tooltip(settled, 0, 0, food: false)).not_to include("becomes")
      expect(JSON.parse(helper.map_cell_sector_json(settled, food: false))["pending_designation"]).to be_nil
    end
  end

  # R-95
  describe "#map_sector?" do
    it "is true only where x + y is even, negative coordinates included" do
      expect(helper.map_sector?(0, 0)).to be(true)
      expect(helper.map_sector?(-3, 1)).to be(true)
      expect(helper.map_sector?(1, 0)).to be(false)
      expect(helper.map_sector?(-2, 1)).to be(false)
    end
  end

  describe "#map_cell_sector_json" do
    it "gives the mobility estimate an owned sector's efficiency, roads, mobility and stock by item letter" do
      cell = { "tier" => "owned", "char" => "m", "nav" => "land",
               "sect" => { "effic" => 100, "road" => 40, "mobil" => 127, "civil" => 1000, "milit" => 5, "min" => 30, "gold" => 2 } }

      expect(JSON.parse(helper.map_cell_sector_json(cell, food: false))).to include(
        "effic" => 100, "road" => 40, "mobil" => 127, "nav" => "land", "pending_designation" => nil, "designation_name" => "mine",
        "items" => { "c" => 1000, "m" => 5 },
        "distribution" => { "center" => nil, "thresholds" => [] }
      )
    end

    it "is nil for a sector the player does not own" do
      expect(helper.map_cell_sector_json({ "tier" => "sighted", "sect" => nil }, food: false)).to be_nil
      expect(helper.map_cell_sector_json(nil, food: false)).to be_nil
    end
  end

  # R-95
  describe "an owned sector's figures in the hover and the panel" do
    let(:mine) do
      { "x" => 4, "y" => 0, "char" => "m", "tier" => "owned",
        "sect" => { "effic" => 100, "mobil" => 127, "civil" => 1000, "milit" => 1, "uw" => 0, "food" => 7,
                    "iron" => 2897, "dust" => 0, "min" => 79, "gold" => 47, "fert" => 12, "ocontent" => 0, "uran" => 48 } }
    end

    it "lists the same labels in the same order in both, people always and other items only when held" do
      hover = helper.map_cell_tooltip(mine, 4, 0, food: false)
      panel = JSON.parse(helper.map_cell_sector_json(mine, food: false))["stats"]

      expect(hover).to eq(<<~TEXT.chomp)
        (4, 0)  Owned
        Des m  Eff 100%  Mob 127
        (mine)
        Civ 1000  Mil 1  Uw 0
        Iron 2897
        Ore 79  Gold 47  Crude 0  Uran 48
      TEXT
      expect(panel.map(&:first)).to eq(%w[Eff Mob Civ Mil Uw Iron Ore Gold Crude Uran])
      expect(panel.map { |label, value, _| "#{label} #{value}" }.join("  "))
        .to eq(hover.lines.drop(1).map(&:chomp).reject { |line| line == "(mine)" }.join("  ").delete_prefix("Des m  "))
    end

    it "shows food and fertility only in a game that uses food" do
      expect(helper.map_cell_tooltip(mine, 4, 0, food: true)).to include("Uw 0  Food 7", "Fert 12  Ore 79")
      expect(JSON.parse(helper.map_cell_sector_json(mine, food: true))["stats"].map(&:first)).to include("Food", "Fert")
      expect(helper.map_cell_tooltip(mine, 4, 0, food: false)).not_to include("Food", "Fert")
    end
  end

  # R-129
  describe "a sector's distribution center and thresholds" do
    let(:distributing) do
      { "x" => 2, "y" => 0, "char" => "m", "tier" => "owned",
        "sect" => { "xloc" => 2, "yloc" => 0, "xdist" => 0, "ydist" => 0, "f_dist" => 100, "i_dist" => 50, "c_dist" => 0 } }
    end
    let(:home) do
      { "x" => 0, "y" => 0, "char" => "c", "tier" => "owned",
        "sect" => { "xloc" => 0, "yloc" => 0, "xdist" => 0, "ydist" => 0, "o_dist" => 20 } }
    end

    it "shows a center elsewhere and the thresholds above 0 in the hover" do
      expect(helper.map_cell_tooltip(distributing, 2, 0, food: true)).to end_with("Distributes to 0,0\nThresholds: Iron 50  Food 100")
    end

    it "gives the panel the center and each threshold under the panel's short labels" do
      expect(JSON.parse(helper.map_cell_sector_json(distributing, food: true))["distribution"]).to eq(
        "center" => "0,0", "thresholds" => [ [ "Iron", 50, "Iron ore" ], [ "Food", 100, "Food" ] ]
      )
    end

    it "names no center for a sector whose center is itself, but still shows its thresholds" do
      expect(helper.map_cell_tooltip(home, 0, 0, food: false)).not_to include("Distributes")
      expect(helper.map_cell_tooltip(home, 0, 0, food: false)).to end_with("Thresholds: Oil 20")
      expect(JSON.parse(helper.map_cell_sector_json(home, food: false))["distribution"]).to eq(
        "center" => nil, "thresholds" => [ [ "Oil", 20, "Oil" ] ]
      )
    end
  end

  # R-95
  describe "#designation_name" do
    it "names a designation, shortening the names too wide for the inspector's column" do
      expect(helper.designation_name("h")).to eq("harbor")
      expect(helper.designation_name(")")).to eq("radar")
      expect(helper.designation_name("?")).to be_nil
    end

    it "keeps every name it gives within twelve characters" do
      names = EmpireCommands::PromptTranslator::DESIGNATIONS.keys.map { |char| helper.designation_name(char) }

      expect(names.map(&:length).max).to be <= 12
    end
  end

  # R-99
  describe "#sector_table_columns" do
    it "keeps the sector panel's order" do
      full = SectorUnits::CARGO.to_h { |field, _, _| [ field, 1 ] }
      panel = helper.map_cell_stat_groups(full, food: true).flatten(1).map(&:first)
      table = helper.sector_table_columns(food: true).map(&:first)

      expect(panel & table).to eq(table)
    end

    it "leaves out food and fertility in a game without food" do
      expect(helper.sector_table_columns(food: false).map(&:first)).not_to include("Food", "Fert")
      expect(helper.sector_table_columns(food: true).map(&:first)).to include("Food", "Fert")
    end
  end
end
