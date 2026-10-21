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
  end
end
