require "rails_helper"

RSpec.describe GamesHelper, type: :helper do
  describe "#ranked_standings" do
    it "ranks countries by sectors owned, leading country first" do
      final_state = {
        "sect" => [ { "xloc" => 1, "yloc" => 1, "owner" => 1 },
                    { "xloc" => 2, "yloc" => 1, "owner" => 1 },
                    { "xloc" => 3, "yloc" => 1, "owner" => 2 } ],
        "nat"  => [ { "cnum" => 1, "cname" => "Freedonia" },
                    { "cnum" => 2, "cname" => "Ruritania" } ]
      }

      standings = helper.ranked_standings(nil, final_state)

      expect(standings).to eq([
        { number: 1, name: "Freedonia", sectors: 2 },
        { number: 2, name: "Ruritania", sectors: 1 }
      ])
    end

    it "ignores unclaimed sectors" do
      final_state = { "sect" => [ { "xloc" => 1, "yloc" => 1, "owner" => 0 } ], "nat" => [] }

      expect(helper.ranked_standings(nil, final_state)).to eq([])
    end

    it "falls back to the standings recorded at finish time when no snapshot exists" do
      game = FactoryBot.build(:game, standings: [
        { "number" => 2, "name" => "Ruritania" },
        { "number" => 1, "name" => "Freedonia" }
      ])

      expect(helper.ranked_standings(game, nil)).to eq([
        { number: 2, name: "Ruritania" },
        { number: 1, name: "Freedonia" }
      ])
    end
  end
end
