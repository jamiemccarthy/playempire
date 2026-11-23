require "rails_helper"

# The gateway calls these endpoints many times a minute. Ahoy would treat each
# call as a visit to track, find a non-browser user agent, and log "[ahoy]
# Visit excluded" for every one.
RSpec.describe "Visit tracking on the gateway's endpoints", type: :request do
  let(:secret) { "shared-gateway-secret" }
  # What Net::HTTP sends, which is what the gateway uses.
  let(:headers) { { "Authorization" => "Bearer #{secret}", "HTTP_USER_AGENT" => "Ruby" } }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("EMPIRE_GATEWAY_SECRET").and_return(secret)
    allow(Ahoy::Tracker).to receive(:new).and_call_original
  end

  it "skips Ahoy on Empire output posts" do
    output = { kind: "flash", text: "A telegram arrives" }

    post "/internal/games/alpha/countries/Freedonia/output", params: { output: output }, headers: headers, as: :json

    expect(Ahoy::Tracker).not_to have_received(:new)
  end

  it "skips Ahoy on connection lookups" do
    FactoryBot.create(:game, name: "alpha", empire_host: "playempire-empire-alpha", empire_port: 6665)

    get "/internal/games/alpha/connection", headers: headers

    expect(response).to have_http_status(:ok)
    expect(Ahoy::Tracker).not_to have_received(:new)
  end
end
