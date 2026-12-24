require "rails_helper"

# R-148
RSpec.describe "An admin creating a game", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin, max_pending_or_running_games: 0) }

  before do
    post session_path, params: { email_address: admin.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  it "records the admin as creator, and applies none of the player's bounds or caps" do
    stub_const("Game::MAX_PENDING_OR_RUNNING_GAMES", 0)

    post admin_games_path, params: { game: { name: "huge", num_countries: 40, world_x: 256, world_y: 100, sectors_per_country: 1200,
                                            mountain_percent: 60, coast_percent: 80, islands_per_country: 8, island_size: 20,
                                             etu_per_update: 60, max_btus: 640, update_minutes: 1,
                                             blitz: "1", reminder_offset_minutes: 0 } }

    game = Game.find_by!(name: "huge")
    expect(game.created_by).to eq(admin)
    expect(response).to redirect_to(admin_game_path("huge"))
  end

  it "shows who created a game on its admin page" do
    player = FactoryBot.create(:user)
    game = FactoryBot.create(:game, created_by: player)
    allow(ContainerManager).to receive(:new).and_return(instance_double(ContainerManager, availability: :available))

    get admin_game_path(game)

    expect(response.body).to include("Created by")
    expect(response.body).to include("#{player.email_address} (player)")
  end
end
