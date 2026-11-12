require "rails_helper"

RSpec.describe Empire::Directions, type: :model do
  describe "OFFSETS" do
    it "matches the six movement letters from empserver's dir.c" do
      expect(described_class::OFFSETS.keys.sort).to eq(%w[b g j n u y])
    end

    it "has horizontal moves change x by 2 and diagonal by 1" do
      expect(described_class::OFFSETS["j"]).to eq([ 2, 0 ])
      expect(described_class::OFFSETS["g"]).to eq([ -2, 0 ])
      expect(described_class::OFFSETS["u"]).to eq([ 1, -1 ])
      expect(described_class::OFFSETS["y"]).to eq([ -1, -1 ])
      expect(described_class::OFFSETS["n"]).to eq([ 1, 1 ])
      expect(described_class::OFFSETS["b"]).to eq([ -1, 1 ])
    end
  end

  # R-64
  describe ".walk" do
    it "returns the origin as the first point" do
      points = described_class.walk(0, 0, "")
      expect(points).to eq([ [ 0, 0 ] ])
    end

    it "walks right with j" do
      points = described_class.walk(0, 0, "jjj")
      expect(points).to eq([ [ 0, 0 ], [ 2, 0 ], [ 4, 0 ], [ 6, 0 ] ])
    end

    it "walks left with g" do
      points = described_class.walk(6, 0, "ggg")
      expect(points).to eq([ [ 6, 0 ], [ 4, 0 ], [ 2, 0 ], [ 0, 0 ] ])
    end

    it "walks up-right with u" do
      points = described_class.walk(0, 0, "u")
      expect(points).to eq([ [ 0, 0 ], [ 1, -1 ] ])
    end

    it "walks up-left with y" do
      points = described_class.walk(0, 0, "y")
      expect(points).to eq([ [ 0, 0 ], [ -1, -1 ] ])
    end

    it "walks down-right with n" do
      points = described_class.walk(0, 0, "n")
      expect(points).to eq([ [ 0, 0 ], [ 1, 1 ] ])
    end

    it "walks down-left with b" do
      points = described_class.walk(0, 0, "b")
      expect(points).to eq([ [ 0, 0 ], [ -1, 1 ] ])
    end

    it "stops at h" do
      points = described_class.walk(0, 0, "jjhjj")
      expect(points).to eq([ [ 0, 0 ], [ 2, 0 ], [ 4, 0 ] ])
    end

    it "skips v and m (non-movement letters)" do
      points = described_class.walk(0, 0, "jvj")
      expect(points).to eq([ [ 0, 0 ], [ 2, 0 ], [ 4, 0 ] ])
    end

    it "handles mixed routes" do
      points = described_class.walk(0, 0, "jun")
      expect(points).to eq([ [ 0, 0 ], [ 2, 0 ], [ 3, -1 ], [ 4, 0 ] ])
    end

    it "always stays on even x+y parity" do
      points = described_class.walk(0, 0, "yugjbn")
      points.each do |x, y|
        expect((x + y).even?).to be true
      end
    end

    it "is case-insensitive" do
      expect(described_class.walk(0, 0, "JJJ")).to eq(described_class.walk(0, 0, "jjj"))
    end
  end

  # R-75
  describe ".step_between" do
    it "names the letter for each of the six neighbors" do
      described_class::OFFSETS.each do |letter, (dx, dy)|
        expect(described_class.step_between(1, 1, 1 + dx, 1 + dy)).to eq(letter)
      end
    end

    it "is nil for a sector that isn't next to it, or the same sector" do
      expect(described_class.step_between(0, 0, 4, 0)).to be_nil
      expect(described_class.step_between(0, 0, 0, 0)).to be_nil
    end

    it "counts a step across the world's edge" do
      expect(described_class.step_between(6, 0, -8, 0, world_x: 16, world_y: 8)).to eq("j")
      expect(described_class.step_between(-1, -4, 0, 3, world_x: 16, world_y: 8)).to eq("u")
      expect(described_class.step_between(6, 0, -8, 0)).to be_nil
    end
  end
end
