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
end
