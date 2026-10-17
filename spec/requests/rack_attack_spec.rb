require "rails_helper"

RSpec.describe "Rate limiting", type: :request, rack_attack: true do
  it "throttles POST /session after 5 attempts from the same IP" do
    6.times { post session_path, params: { email_address: "nobody@example.com", password: "x" } }

    expect(response).to redirect_to("/rate_limited")
  end

  it "throttles POST /signup after 3 attempts from the same IP within an hour" do
    4.times { post signup_create_path, params: { secret: "wrong", email_address: "nobody@example.com" } }

    expect(response).to redirect_to("/rate_limited")
  end

  # R-80
  it "throttles forum writes from one address past 30 in 10 minutes, across accounts" do
    category = FactoryBot.create(:forum_category)
    path = "/forum/categories/#{category.id}/threads"

    31.times { post path, params: { forum_thread: { title: "t", body: "b" } } }

    expect(response).to redirect_to("/rate_limited")
  end

  describe "the gateway's internal endpoints" do
    let(:secret) { "shared-gateway-secret" }
    let(:path) { "/internal/games/alpha/countries/Freedonia/output" }

    # One more request than the generic per-IP limit (300 per 5 minutes).
    let(:over_limit) { 301 }

    before do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("EMPIRE_GATEWAY_SECRET").and_return(secret)
    end

    # R-13
    it "does not throttle requests carrying the shared secret" do
      over_limit.times { post path, params: {}, as: :json, headers: { "Authorization" => "Bearer #{secret}" } }

      expect(response).not_to redirect_to("/rate_limited")
    end

    # R-13
    it "throttles requests without the shared secret" do
      over_limit.times { post path, params: {}, as: :json }

      expect(response).to redirect_to("/rate_limited")
    end

    # R-13
    it "throttles requests carrying a wrong secret" do
      over_limit.times { post path, params: {}, as: :json, headers: { "Authorization" => "Bearer wrong" } }

      expect(response).to redirect_to("/rate_limited")
    end
  end
end
