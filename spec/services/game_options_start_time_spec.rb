require "rails_helper"

RSpec.describe GameOptions, type: :service do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.utc(2026, 10, 20, 12, 0, 0) }

  # R-107
  it "refuses a starts_at more than PAST_START_LIMIT ago and says what to do instead" do
    travel_to(now) do
      expect { GameOptions.new(name: "alpha", starts_at: now - GameOptions::PAST_START_LIMIT - 1.second) }
        .to raise_error(GameOptions::Invalid, /starts_at .* is more than 1 hour in the past; pick a later time.*blank/)
    end
  end

  # R-107
  it "treats a starts_at within PAST_START_LIMIT ago, or exactly now, as blank: start now" do
    travel_to(now) do
      [ now - GameOptions::PAST_START_LIMIT, now - 1.minute, now ].each do |time|
        options = GameOptions.new(name: "alpha", starts_at: time)
        expect(options.starts_at).to be_nil
        expect(options.game_attributes).not_to have_key(:starts_at)
      end
    end
  end

  # R-107
  it "keeps a future starts_at" do
    travel_to(now) do
      expect(GameOptions.new(name: "alpha", starts_at: now + 1.minute).starts_at).to eq(now + 1.minute)
    end
  end

  # R-107
  it "accepts a blank starts_at" do
    expect(GameOptions.new(name: "alpha", starts_at: nil).starts_at).to be_nil
  end

  # R-107
  it "takes the start time as stored when restoring options already checked" do
    travel_to(now) do
      past = now - 1.day
      expect(GameOptions.restore(name: "alpha", starts_at: past).starts_at).to eq(past)
    end
  end
end
