require "rails_helper"

RSpec.describe ApplicationHelper, type: :helper do
  include ActiveSupport::Testing::TimeHelpers

  describe "#human_timestamp" do
    # R-113
    it "gives a time the browser rewrites into the viewer's zone, then Rails' relative phrase" do
      travel_to Time.utc(2026, 9, 26, 15, 0, 0) do
        result = helper.human_timestamp(Time.utc(2026, 9, 26, 1, 0, 0))
        expect(result).to start_with('<time datetime="2026-09-26T01:00:00Z" data-controller="local-time">2026-09-26 01:00 UTC</time> (')
        expect(result).to end_with("hours ago)")
      end
    end

    it "is empty for nil" do
      expect(helper.human_timestamp(nil)).to eq("")
    end
  end

  describe "#next_opening_tag" do
    # R-113
    it "renders the next opening as a <time> with UTC text for the browser to rewrite" do
      travel_to Time.utc(2027, 1, 5, 14) do
        result = helper.next_opening_tag(PlayHours.new(opens: 13, closes: 14))

        expect(result).to eq('<time datetime="2027-01-06T13:00:00Z" data-play-hours-target="opening">13:00 UTC</time>')
      end
    end
  end

  describe "#local_time_tag" do
    # R-113
    it "gives the time of day alone, to the second, when asked for :time" do
      result = helper.local_time_tag(Time.utc(2026, 9, 26, 1, 2, 3), format: :time)
      expect(result).to eq('<time datetime="2026-09-26T01:02:03Z" data-controller="local-time" data-local-time-format-value="time">01:02:03 UTC</time>')
    end
  end
end
