require "rails_helper"

RSpec.describe "Route preview", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:gateway_session) { { "id" => "sess-1", "phase" => "playing", "awaiting" => "command" } }
  let(:params) { { from_x: 0, from_y: 0, to_x: 4, to_y: 2 } }

  def sign_in(account)
    post session_path, params: { email_address: account.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def batch(*texts)
    { "lines" => texts.map { |text| { "runs" => [ { "text" => text } ] } }, "prompt" => nil, "discarded" => nil }
  end

  before do
    ActionController::Base.cache_store.clear
    allow(EmpireGateway).to receive(:open_session).and_return(gateway_session)
    allow(EmpireGateway).to receive(:run_command)
      .and_return(batch("Best path from 0,0 to 4,2 is jjnh (cost 1.200)"))
  end

  # R-75
  it "asks bestpath on the player's own session and returns the letters" do
    sign_in(user)

    post game_route_preview_path(game), params: params, as: :json

    expect(response.parsed_body).to eq({ "path" => "jjnh" })
    expect(EmpireGateway).to have_received(:run_command)
      .with(game: "alpha", session_id: "sess-1", line: "bestpath 0,0 4,2", timeout: 5)
    expect(EmpireGateway).to have_received(:open_session).with(hash_including(country: country.gateway_name))
  end

  # Against replies recorded from a real game: a new country owns its capital
  # at 0,0 and, once it leaves sanctuary, the sector at 2,0 too.
  context "from a real game" do
    def play_as(name)
      FactoryBot.create(:country, game: game, user: other_player, number: 2, name: name)
      sign_in(other_player)
    end

    let(:other_player) { FactoryBot.create(:user) }

    # R-75
    it "returns the letters of Empire's own route between two owned sectors" do
      EmpireReplies.use(self, "route_previews/owned_route") { |world| world.country("Pathfinder", "break") }
      play_as("Pathfinder")

      post game_route_preview_path(game), params: { from_x: 0, from_y: 0, to_x: 2, to_y: 0 }, as: :json

      expect(response.parsed_body["path"]).to match(/\A[yugjbn]+h\z/)
    end

    # R-75
    it "returns no path to a sector the country doesn't own, where Empire prints nothing" do
      EmpireReplies.use(self, "route_previews/unowned_destination") { |world| world.country("Wanderer", "break") }
      play_as("Wanderer")

      post game_route_preview_path(game), params: { from_x: 0, from_y: 0, to_x: 20, to_y: 0 }, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq({ "path" => nil })
    end
  end

  # R-75
  it "returns no path when Empire says none exists" do
    allow(EmpireGateway).to receive(:run_command).and_return(batch("No owned path from 0,0 to 4,2 exists!"))
    sign_in(user)

    post game_route_preview_path(game), params: params, as: :json

    expect(response.parsed_body).to eq({ "path" => nil })
  end

  # R-75
  it "returns no path when Empire printed nothing" do
    allow(EmpireGateway).to receive(:run_command).and_return(batch)
    sign_in(user)

    post game_route_preview_path(game), params: params, as: :json

    expect(response.parsed_body).to eq({ "path" => nil })
  end

  # R-75
  it "returns no path when a question is open on the session" do
    allow(EmpireGateway).to receive(:run_command).and_raise(EmpireGateway::AwaitingAnswer)
    sign_in(user)

    post game_route_preview_path(game), params: params, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq({ "path" => nil })
  end

  # R-75
  it "returns no path when the gateway does not reply in time" do
    allow(EmpireGateway).to receive(:run_command).and_raise(EmpireGateway::ReplyTimeout)
    sign_in(user)

    post game_route_preview_path(game), params: params, as: :json

    expect(response.parsed_body).to eq({ "path" => nil })
  end

  # R-75
  it "refuses coordinates that are not integers, without asking Empire" do
    sign_in(user)

    [ { from_x: "0; dump", from_y: 0, to_x: 4, to_y: 2 },
      { from_x: 0, from_y: 0, to_x: "4 5", to_y: 2 },
      { from_x: 0, from_y: 0, to_x: 4 },
      { from_x: 0, from_y: 0, to_x: 4, to_y: 1_000_000 } ].each do |bad|
      post game_route_preview_path(game), params: bad, as: :json
      expect(response).to have_http_status(:bad_request)
    end
    expect(EmpireGateway).not_to have_received(:run_command)
  end

  # R-75
  it "does not run for someone who is not signed in" do
    post game_route_preview_path(game), params: params, as: :json

    expect(response).not_to have_http_status(:ok)
    expect(EmpireGateway).not_to have_received(:run_command)
  end

  # R-75
  it "does not run for a user with no country in the game" do
    sign_in(FactoryBot.create(:user))

    post game_route_preview_path(game), params: params, as: :json

    expect(response).not_to have_http_status(:ok)
    expect(EmpireGateway).not_to have_received(:run_command)
  end

  # R-75
  it "limits each country to 30 previews a minute" do
    sign_in(user)

    31.times { post game_route_preview_path(game), params: params, as: :json }

    expect(response).to have_http_status(:too_many_requests)
    expect(EmpireGateway).to have_received(:run_command).exactly(30).times
  end
end
