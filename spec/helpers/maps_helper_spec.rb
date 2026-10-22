require "rails_helper"

RSpec.describe MapsHelper, type: :helper do
  describe "#map_cell_sector_json" do
    it "gives the mobility estimate an owned sector's efficiency, roads, mobility and stock by item letter" do
      cell = { "tier" => "owned", "sect" => { "effic" => 100, "road" => 40, "mobil" => 127,
                                              "civil" => 1000, "milit" => 5, "min" => 30, "gold" => 2 } }

      expect(JSON.parse(helper.map_cell_sector_json(cell))).to eq(
        "effic" => 100, "road" => 40, "mobil" => 127, "items" => { "c" => 1000, "m" => 5 },
        "ground" => [ [ "Fert", nil ], [ "Ore", 30 ], [ "Gold", 2 ], [ "Crude", nil ], [ "Uran", nil ] ]
      )
    end

    it "is nil for a sector the player does not own" do
      expect(helper.map_cell_sector_json({ "tier" => "sighted", "sect" => nil })).to be_nil
      expect(helper.map_cell_sector_json(nil)).to be_nil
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

  describe "SECTOR_COMMANDS" do
    it "puts the selected sector's x,y into each line exactly once" do
      lines = MapsHelper::SECTOR_COMMANDS.map { |_label, text| format(text, "2,0") }

      expect(lines).to include("designate 2,0 ", "census 2,0")
      expect(lines).to all(include("2,0"))
    end
  end
end
