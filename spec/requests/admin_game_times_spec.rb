require "rails_helper"

RSpec.describe "Admin game start and end times", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:admin) { FactoryBot.create(:user, :admin) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def valid_game_params(overrides = {})
    { name: "alpha", num_countries: 4, world_x: 64, world_y: 32,
      etu_per_update: 60, max_btus: 1200, update_minutes: 10, blitz: "0",
      reminder_offset_minutes: 1440 }.merge(overrides)
  end

  before { sign_in_as(admin) }

  let(:orchestrator) { instance_double(GameOrchestrator, call: nil) }
  let(:captured) { [] }

  before do
    allow(GameOrchestrator).to receive(:new) do |options|
      captured << options
      orchestrator
    end
  end

  def post_times(zone, starts_at, ends_at = nil)
    post admin_games_path, params: { game: valid_game_params(time_zone: zone, starts_at: starts_at, ends_at: ends_at) }
  end

  # R-107
  it "stores a local time as the UTC instant that zone has on that date, either side of a daylight-saving change" do
    travel_to(Time.utc(2026, 10, 20, 12, 0, 0)) do
      post_times("America/New_York", "2026-10-31T19:00", "2026-11-01T19:00")
      expect(response).to have_http_status(:found)
      expect(captured.last.starts_at).to eq(Time.utc(2026, 10, 31, 23, 0, 0)) # EDT, UTC-4
      expect(captured.last.ends_at).to eq(Time.utc(2026, 11, 2, 0, 0, 0))     # EST, UTC-5
    end
  end

  # R-107
  it "refuses a time with an unknown or missing zone and creates nothing" do
    travel_to(Time.utc(2026, 10, 20, 12, 0, 0)) do
      [ "Not/AZone", "" ].each do |zone|
        post_times(zone, "2026-10-21T19:00")
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.body).to include("which time zone your browser is in")
      end
      expect(captured).to be_empty
    end
  end

  # R-107
  it "refuses a past start typed in the admin's zone and keeps what was typed" do
    travel_to(Time.utc(2026, 10, 20, 12, 0, 0)) do
      post_times("America/New_York", "2026-10-20T07:00") # 11:00 UTC, an hour ago
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("is in the past")
      expect(response.body).to include('value="2026-10-20T07:00"')
      expect(response.body).to include('value="America/New_York"')
    end
  end

  # R-107
  it "needs no zone when both times are blank" do
    post_times("", "", "")
    expect(response).to have_http_status(:found)
    expect(captured.last.starts_at).to be_nil
  end
end
