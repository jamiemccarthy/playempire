require "rails_helper"

# R-141
RSpec.describe WorldLand do
  def largest(world_x, world_y, num_countries)
    described_class.new(world_x: world_x, world_y: world_y, num_countries: num_countries).largest_per_country
  end

  it "counts only the x,y pairs that are sectors" do
    expect(described_class.new(world_x: 64, world_y: 32, num_countries: 1).world_sectors).to eq(1024)
  end

  # Each expected limit is just under what fairland was measured to place at
  # least 75% of the time on its first of ten tries (2026-12-21): 46, 34, 23
  # and 17 sectors on a 64×32 world, 120 and 43 on a 64×64 one.
  it "stays within what fairland was measured to place" do
    expect(largest(64, 32, 10)).to eq(43)
    expect(largest(64, 32, 13)).to be_between(28, 34)
    expect(largest(64, 32, 20)).to be_between(14, 17)
    expect(largest(64, 64, 10)).to be_between(100, 120)
    expect(largest(64, 64, 20)).to be_between(36, 43)
  end

  it "allows a tall world less than a wide one of the same size, as fairland places less there" do
    # Measured on 64×128 with 20 countries: 66 sectors.
    expect(largest(64, 128, 20)).to be_between(55, 66)
    expect(largest(128, 64, 20)).to be > 90
  end

  it "is zero, not a negative number squared, when there is no room at all" do
    expect(largest(4, 4, 8)).to eq(0)
  end
end
