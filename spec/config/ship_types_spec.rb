require "rails_helper"

# config/empire/ship_types replaces Empire's whole ship table in every new
# game (D-84). EmpireFiles::ShipTypes makes it from Empire's.
#
# R-140
RSpec.describe "the game's ship types", type: :config do
  # Empire's number for each type, once per line that defines it.
  def types
    Rails.root.join("config/empire/ship_types").readlines.filter_map { |line| line[/\A\s*(\d+)\s+"/, 1]&.to_i }
  end

  # Empire's file has the trade ship commented out, for games that want it.
  commented_out = 5

  it "are all of Empire's that are in use but the one left out, each with its three lines" do
    expect(types.tally).to eq(((0..types.max).to_a - [ EmpireFiles::ShipTypes::LEFT_OUT, commented_out ]).index_with(3))
  end
end
