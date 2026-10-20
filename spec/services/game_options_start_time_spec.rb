require "rails_helper"

RSpec.describe GameOptions, type: :service do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.utc(2026, 10, 20, 12, 0, 0) }

  # R-107
  it "refuses a starts_at beyond the grace and says what to do instead" do
    travel_to(now) do
      expect { GameOptions.new(name: "alpha", starts_at: now - GameOptions::START_GRACE - 1.second) }
        .to raise_error(GameOptions::Invalid, /starts_at .* is in the past; leave it blank.*later time/)
    end
  end

  # R-107
  it "accepts a starts_at within the grace, now, or later" do
    travel_to(now) do
      [ now - GameOptions::START_GRACE, now, now + 1.hour ].each do |time|
        expect(GameOptions.new(name: "alpha", starts_at: time).starts_at).to eq(time)
      end
    end
  end

  # R-107
  it "accepts a blank starts_at" do
    expect(GameOptions.new(name: "alpha", starts_at: nil).starts_at).to be_nil
  end
end
