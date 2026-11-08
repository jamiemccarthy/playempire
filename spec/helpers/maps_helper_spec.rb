require "rails_helper"

RSpec.describe MapsHelper, type: :helper do
  # R-95
  describe "a designation that takes effect at the next update" do
    let(:pending) { { "x" => 4, "y" => 0, "char" => "-", "new_char" => "h", "tier" => "owned", "sect" => { "effic" => 40 } } }
    let(:settled) { { "x" => 0, "y" => 0, "char" => "c", "new_char" => "c", "tier" => "owned", "sect" => { "effic" => 100 } } }

    it "shows beside the current one in the sector table, the tooltip and the panel's data" do
      expect(helper.map_cell_designation_text(pending)).to eq("- → h")
      expect(helper.map_cell_tooltip(pending, 4, 0)).to include("becomes h at the next update")
      expect(JSON.parse(helper.map_cell_sector_json(pending))["pending_designation"]).to eq("h")
    end

    it "is left out when the sector already has the designation it will keep" do
      expect(helper.map_cell_designation_text(settled)).to eq("c")
      expect(helper.map_cell_tooltip(settled, 0, 0)).not_to include("becomes")
      expect(JSON.parse(helper.map_cell_sector_json(settled))["pending_designation"]).to be_nil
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
      cell = { "tier" => "owned", "char" => "m", "sect" => { "effic" => 100, "road" => 40, "mobil" => 127,
                                                            "civil" => 1000, "milit" => 5, "min" => 30, "gold" => 2 } }

      expect(JSON.parse(helper.map_cell_sector_json(cell))).to eq(
        "effic" => 100, "road" => 40, "mobil" => 127, "pending_designation" => nil, "designation_name" => "mine",
        "items" => { "c" => 1000, "m" => 5 },
        "ground" => [ [ "Fert", nil ], [ "Ore", 30 ], [ "Gold", 2 ], [ "Crude", nil ], [ "Uran", nil ] ],
        "distribution" => { "center" => nil, "thresholds" => [] }
      )
    end

    it "is nil for a sector the player does not own" do
      expect(helper.map_cell_sector_json({ "tier" => "sighted", "sect" => nil })).to be_nil
      expect(helper.map_cell_sector_json(nil)).to be_nil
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
      expect(helper.map_cell_tooltip(distributing, 2, 0)).to end_with("distributes to 0,0\nthresholds: iron 50, food 100")
    end

    it "gives the panel the center and each threshold under the panel's short labels" do
      expect(JSON.parse(helper.map_cell_sector_json(distributing))["distribution"]).to eq(
        "center" => "0,0", "thresholds" => [ [ "Iron", 50, "Iron ore" ], [ "Food", 100, "Food" ] ]
      )
    end

    it "names no center for a sector whose center is itself, but still shows its thresholds" do
      expect(helper.map_cell_tooltip(home, 0, 0)).not_to include("distributes")
      expect(helper.map_cell_tooltip(home, 0, 0)).to end_with("thresholds: oil 20")
      expect(JSON.parse(helper.map_cell_sector_json(home))["distribution"]).to eq(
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
  describe "SECTOR_TABLE_COLUMNS" do
    it "runs from early-game to late-game importance" do
      expect(MapsHelper::SECTOR_TABLE_COLUMNS.map(&:first)).to eq(
        %w[Eff Mob Civ Mil Food Fert Ore Gold Iron Crude Uran Oil Dust]
      )
    end

    it "keeps the in-ground columns in the same relative order as the sector panel" do
      ground_labels = MapsHelper::SECTOR_GROUND_COLUMNS.map(&:first)
      table_ground = MapsHelper::SECTOR_TABLE_COLUMNS.map(&:first) & ground_labels
      expect(table_ground).to eq(ground_labels)
    end
  end
end
