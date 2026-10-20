require "rails_helper"

RSpec.describe "Game clock on the play page", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:next_update) { Time.utc(2026, 10, 20, 12, 0, 0) }
  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "running", turn: 42, next_update_at: next_update, update_minutes: 30)
  end

  before do
    FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia")
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
    allow(EmpireGateway).to receive(:open_session)
      .and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "command" })
    allow(EmpireGateway).to receive(:run_command)
  end

  # R-90
  it "shows the turn, the countdown target and the update frequency without running an Empire command" do
    get game_play_path(game)

    expect(response.body).to include('id="game-clock"')
    expect(response.body).to include("42")
    expect(response.body).to include('data-countdown-starts-at-value="2026-10-20T12:00:00Z"')
    expect(response.body).to include("every 30 minutes")
    expect(EmpireGateway).not_to have_received(:run_command)
  end

  # R-90
  it "renders a placeholder clock for a game with no turn or next update yet" do
    game.update!(turn: nil, next_update_at: nil)

    get game_play_path(game)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('id="game-clock"')
    expect(response.body).not_to include("data-countdown-starts-at-value")
  end
end
