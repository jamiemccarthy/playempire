require "rails_helper"

RSpec.describe ApplicationHelper, type: :helper do
  include ActiveSupport::Testing::TimeHelpers

  describe "#human_timestamp" do
    it "combines the UTC timestamp with Rails' relative phrase" do
      travel_to Time.utc(2026, 9, 26, 15, 0, 0) do
        result = helper.human_timestamp(Time.utc(2026, 9, 26, 1, 0, 0))
        expect(result).to start_with("2026-09-26T01:00:00Z (")
        expect(result).to end_with("hours ago)")
      end
    end

    it "is empty for nil" do
      expect(helper.human_timestamp(nil)).to eq("")
    end
  end
end
