require "rails_helper"

RSpec.describe NationsHelper, type: :helper do
  describe "#friendly_time" do
    let(:now) { Time.utc(2026, 10, 21, 15, 0, 0) }

    def friendly(seconds_ago) = helper.friendly_time(now - seconds_ago, now: now)

    # R-110
    it "says 'just now' under a minute and counts minutes from 60 seconds" do
      expect(friendly(0)).to eq("just now")
      expect(friendly(59)).to eq("just now")
      expect(friendly(60)).to eq("1 minute ago")
      expect(friendly(119)).to eq("1 minute ago")
      expect(friendly(3 * 60)).to eq("3 minutes ago")
      expect(friendly(59 * 60 + 59)).to eq("59 minutes ago")
    end

    # R-110
    it "counts hours from 60 minutes through 36 hours" do
      expect(friendly(60 * 60)).to eq("1 hour ago")
      expect(friendly(2 * 3600 - 1)).to eq("1 hour ago")
      expect(friendly(28 * 3600)).to eq("28 hours ago")
      expect(friendly(36 * 3600)).to eq("36 hours ago")
    end

    # R-110
    it "switches to an abbreviated month, day and 24-hour time beyond 36 hours" do
      expect(friendly(36 * 3600 + 60)).to eq("Oct. 20 02:59")
      expect(helper.friendly_time(Time.utc(2026, 10, 21, 14, 51), now: now + 5 * 86_400)).to eq("Oct. 21 14:51")
    end

    # R-110
    it "uses AP month abbreviations" do
      months = (1..12).map { |m| helper.friendly_time(Time.utc(2026, m, 3, 9, 5), now: Time.utc(2027, 6, 1)) }
      expect(months.map { |text| text.split.first }).to eq(
        %w[Jan. Feb. March April May June July Aug. Sept. Oct. Nov. Dec.]
      )
      expect(months.first).to eq("Jan. 3 09:05")
    end
  end

  describe "#nation_timestamp" do
    # R-110
    it "renders a time element carrying the exact moment, for the browser to localise" do
      html = helper.nation_timestamp(Time.utc(2026, 10, 21, 14, 51, 7).to_i)

      expect(html).to include('datetime="2026-10-21T14:51:07Z"')
      expect(html).to include('title="2026-10-21 14:51:07 UTC"')
      expect(html).to include('data-controller="local-time"').and include('data-local-time-format-value="friendly"')
    end

    it "says never for a country that has not logged in" do
      expect(helper.nation_timestamp(0)).to eq("never")
    end
  end
end
