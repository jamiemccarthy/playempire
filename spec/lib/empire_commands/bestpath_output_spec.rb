require "rails_helper"

# The sample lines are the formats in `c_bestpath` (src/lib/commands/best.c) as
# written; no dev game was running to capture them from.
RSpec.describe EmpireCommands::BestpathOutput do
  # R-75
  describe ".path" do
    it "returns the direction letters ending in h" do
      text = "Best path from 0,0 to 4,2 is jjnh (cost 1.200)\n"

      expect(described_class.path(text)).to eq("jjnh")
    end

    it "returns a lone h for a path of zero steps" do
      expect(described_class.path("Best path from 0,0 to 0,0 is h (cost 0.000)")).to eq("h")
    end

    it "reads negative coordinates" do
      expect(described_class.path("Best path from -2,0 to 2,-2 is jjuh (cost 0.500)")).to eq("jjuh")
    end

    it "returns nil when Empire says there is no owned path" do
      expect(described_class.path("No owned path from 0,0 to 4,2 exists!")).to be_nil
    end

    it "returns nil for a path cut short by the server's buffer" do
      expect(described_class.path("Best path from 0,0 to 4,2 is jjjj... (cost 1.200)")).to be_nil
    end

    it "returns nil for no output, as when a sector is not owned" do
      expect(described_class.path("")).to be_nil
      expect(described_class.path(nil)).to be_nil
    end

    it "returns nil for text that is not a path line" do
      expect(described_class.path("Best path from 0,0 to 4,2 is rm -rf h (cost 1)")).to be_nil
    end

    it "skips a cut-short line for a usable one after it" do
      text = "Best path from 0,0 to 4,2 is jjjj... (cost 9.000)\nBest path from 0,0 to 2,0 is jh (cost 0.200)"
      expect(described_class.path(text)).to eq("jh")
    end
  end

  # R-75
  describe ".routes" do
    it "reads every line, with where it goes and its cost" do
      text = <<~TEXT
        Best path from 0,0 to -2,0 is gh (cost 0.400)
        No owned path from 0,0 to 4,2 exists!
        Best path from 0,0 to 6,0 is jjj... (cost 1.200)
      TEXT

      expect(described_class.routes(text)).to eq([
        described_class::Route.new(to_x: -2, to_y: 0, path: "gh", cost: 0.4),
        described_class::Route.new(to_x: 4, to_y: 2, path: nil, cost: nil),
        described_class::Route.new(to_x: 6, to_y: 0, path: nil, cost: 1.2)
      ])
    end
  end

  # R-75
  describe ".explore_path" do
    # Printed by a real game for `bestpath 0,0 -2:0,0:2` (Jamie, 2026-11-10).
    let(:around) do
      <<~TEXT
        Best path from 0,0 to -2,0 is gh (cost 0.400)
        Best path from 0,0 to 0,0 is h (cost 0.000)
        Best path from 0,0 to -1,1 is bh (cost 0.400)
        Best path from 0,0 to 0,2 is nbh (cost 0.800)
      TEXT
    end

    it "uses an owned destination's own route" do
      expect(described_class.explore_path(around, to_x: -1, to_y: 1)).to eq("bh")
    end

    it "goes through the cheapest owned neighbor, then steps into the destination" do
      text = "Best path from 0,0 to 0,2 is nbh (cost 0.800)\nBest path from 0,0 to -2,2 is bbh (cost 0.600)"

      expect(described_class.explore_path(text, to_x: -1, to_y: 3)).to eq("bbnh")
    end

    it "is one letter when the start is next to the destination" do
      expect(described_class.explore_path(around, to_x: 1, to_y: 1)).to eq("nh")
    end

    it "steps across the world's edge from a neighbor on the other side" do
      text = "Best path from -6,0 to -8,0 is gh (cost 0.400)"

      expect(described_class.explore_path(text, to_x: 6, to_y: 0, world_x: 16, world_y: 8)).to eq("ggh")
    end

    it "is nil when the destination is owned but has no owned path" do
      text = "No owned path from 0,0 to 4,0 exists!\nBest path from 0,0 to 2,0 is jh (cost 0.200)"

      expect(described_class.explore_path(text, to_x: 4, to_y: 0)).to be_nil
    end

    it "is nil when no neighbor is owned or reachable" do
      expect(described_class.explore_path("", to_x: 10, to_y: 0)).to be_nil
      expect(described_class.explore_path("No owned path from 0,0 to 8,0 exists!", to_x: 10, to_y: 0)).to be_nil
    end

    it "ignores a line for a sector that isn't next to the destination" do
      expect(described_class.explore_path("Best path from 0,0 to 0,0 is h (cost 0.000)", to_x: 4, to_y: 0)).to be_nil
    end
  end
end
