require "rails_helper"

# R-166
RSpec.describe PlayHours do
  def clock(times) = times.map { |time| time.strftime("%-d %H:%M") }

  let(:morning) { Time.utc(2027, 1, 5, 9) }

  describe "#update_times" do
    it "ends with an update at closing time and has none at opening time" do
      hours = described_class.new(opens: 9, closes: 13)

      expect(clock(hours.update_times(every_minutes: 60, after: morning)))
        .to eq([ "5 10:00", "5 11:00", "5 12:00", "5 13:00" ])
    end

    it "counts back from closing time when the interval doesn't divide the hours evenly" do
      hours = described_class.new(opens: 9, closes: 13)

      expect(clock(hours.update_times(every_minutes: 90, after: morning))).to eq([ "5 10:00", "5 11:30", "5 13:00" ])
    end

    it "gives one update, at closing time, when the interval is as long as the hours" do
      hours = described_class.new(opens: 9, closes: 13)

      expect(clock(hours.update_times(every_minutes: 240, after: morning))).to eq([ "5 13:00" ])
    end

    it "gives each its first time strictly after the moment asked about, across midnight" do
      hours = described_class.new(opens: 22, closes: 2)

      expect(clock(hours.update_times(every_minutes: 60, after: Time.utc(2027, 1, 5, 23))))
        .to eq([ "6 00:00", "6 01:00", "6 02:00", "6 23:00" ])
    end
  end

  describe "#open_at?" do
    it "is open from opening time up to, not including, closing time" do
      hours = described_class.new(opens: 22, closes: 2)
      open = [ "21:59", "22:00", "23:59", "00:00", "01:59", "02:00", "12:00" ].index_with do |time|
        hours.open_at?(Time.utc(2027, 1, 5, *time.split(":").map(&:to_i)))
      end

      expect(open).to eq("21:59" => false, "22:00" => true, "23:59" => true, "00:00" => true,
                         "01:59" => true, "02:00" => false, "12:00" => false)
    end

    it "reads a time in any zone as the instant it is" do
      hours = described_class.new(opens: 13, closes: 14)

      expect(hours.open_at?(Time.utc(2027, 1, 5, 13, 30).in_time_zone("America/New_York"))).to be(true)
      expect(hours.open_at?(Time.find_zone("America/New_York").local(2027, 1, 5, 13, 30))).to be(false)
    end

    it "is always open around the clock, whichever hour both are" do
      (0..23).each do |hour|
        hours = described_class.new(opens: 7, closes: 7)
        expect(hours.open_at?(Time.utc(2027, 1, 5, hour))).to be(true)
        expect(hours.minutes).to eq(1440)
      end
    end
  end

  it "gives the next opening after a time" do
    hours = described_class.new(opens: 9, closes: 13)

    expect(hours.next_opening(Time.utc(2027, 1, 5, 8, 59))).to eq(Time.utc(2027, 1, 5, 9))
    expect(hours.next_opening(Time.utc(2027, 1, 5, 13))).to eq(Time.utc(2027, 1, 6, 9))
  end
end
