require "rails_helper"

RSpec.describe "Distribution routes", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let(:country_name) { "Freedonia" }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: country_name) }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  before do
    ActionController::Base.cache_store.clear
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "command" })
  end

  # R-129
  context "from a real game" do
    let(:country_name) { "Distributor" }

    # A new country owns its capital at 0,0 and, once it leaves sanctuary,
    # the sector at 2,0 too.
    it "gives each sector distributing elsewhere, with Empire's best path to its center" do
      EmpireReplies.use(self, "distribution_routes/one_sector_to_the_capital") do |world|
        world.country("Distributor", "break", "distribute 2,0 0,0")
      end
      sign_in

      get game_distribution_routes_path(game), as: :json

      expect(response.parsed_body).to eq(
        "routes" => [ { "x" => 2, "y" => 0, "dist_x" => 0, "dist_y" => 0, "path" => "gh" } ]
      )
    end
  end

  # R-129
  it "answers no routes when the gateway can't read them" do
    allow(EmpireGateway).to receive(:distribution).and_raise(EmpireGateway::AwaitingAnswer, "a question is open")
    sign_in

    get game_distribution_routes_path(game), as: :json

    expect(response.parsed_body).to eq("routes" => nil)
  end

  # R-129
  it "refuses the 7th request within a minute for the same country, without asking the gateway" do
    allow(EmpireGateway).to receive(:distribution).and_return([])
    sign_in

    6.times do
      get game_distribution_routes_path(game), as: :json
      expect(response).to have_http_status(:ok)
    end
    get game_distribution_routes_path(game), as: :json

    expect(response).to have_http_status(:too_many_requests)
    expect(EmpireGateway).to have_received(:distribution).exactly(6).times
  end

  it "sends someone who is not signed in to sign in" do
    get game_distribution_routes_path(game), as: :json

    expect(response).to redirect_to(new_session_path)
  end
end
