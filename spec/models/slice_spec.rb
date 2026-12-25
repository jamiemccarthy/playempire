require "rails_helper"

RSpec.describe Slice, type: :model do
  # R-51
  describe ".for" do
    let(:window) do
      { game: FactoryBot.create(:game), centre_x: 1, centre_y: 3, size: 5, turn_from: 1, turn_to: 9 }
    end

    it "gives the same row for the same window and turns, and another for any other" do
      slice = Slice.for(**window)

      expect(Slice.for(**window)).to eq(slice)
      expect(Slice.for(**window, turn_to: 8)).not_to eq(slice)
    end

    # `create_or_find_by!` is the step `for` takes after finding no row, so calling
    # it with one there is what happens when another request adds the row between.
    it "finds the row another request created first" do
      slice = Slice.for(**window)

      expect(Slice.create_or_find_by!(window)).to eq(slice)
    end
  end
end
