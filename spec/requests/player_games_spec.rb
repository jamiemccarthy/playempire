require "rails_helper"

RSpec.describe "Players creating games", type: :request do
  let(:player) { FactoryBot.create(:user) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def valid_game_params(overrides = {})
    { name: "mine", num_countries: 4, world_x: 64, world_y: 32, sectors_per_country: 34,
      mountain_percent: 10, coast_percent: 10, islands_per_country: 2, island_size: 2,
      etu_per_update: 60, max_btus: 640, update_minutes: 10, blitz: "0",
      starts_at: 1.hour.from_now.utc.strftime("%Y-%m-%dT%H:%M"), time_zone: "UTC",
      reminder_offset_minutes: 1440 }.merge(overrides)
  end

  describe "GET /games/new" do
    it "sends a signed-out visitor to sign in" do
      get new_game_path

      expect(response).to redirect_to(new_session_path)
    end

    it "shows the form and the player's slots" do
      sign_in_as(player)
      FactoryBot.create(:game, created_by: player, status: "running")

      get new_game_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("You have 1 of 2 game slots in use")
      expect(response.body).to include('action="/games"')
    end

    # R-175
    it "says the creator still has to reserve a country, and that players are emailed" do
      sign_in_as(player)

      get new_game_path

      expect(response.body).to include("Creating a game doesn't give you a country in it.")
      expect(response.body).to include("We email everyone who does when the game starts and when it ends.")
    end

    it "shows why in place of the form when every slot is in use" do
      sign_in_as(player)
      2.times { FactoryBot.create(:game, created_by: player, status: "pending") }

      get new_game_path

      expect(response.body).to include("All your slots are in use")
      expect(response.body).not_to include('action="/games"')
    end

    it "reaches the form, not a game named new" do
      sign_in_as(player)

      get "/games/new"

      expect(response.body).to include("New game")
    end
  end

  describe "POST /games" do
    before { sign_in_as(player) }

    it "creates a pending game with the player as its creator, and sends them to its page" do
      expect {
        post games_path, params: { game: valid_game_params }
      }.to change(Game, :count).by(1)

      game = Game.find_by!(name: "mine")
      expect(game.created_by).to eq(player)
      expect(game).to be_pending
      expect(response).to redirect_to(game_path("mine"))
    end

    it "re-renders the form with the reason and creates nothing when a choice is out of bounds" do
      expect {
        post games_path, params: { game: valid_game_params(update_minutes: 5) }
      }.not_to change(Game, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Minutes between updates must be from 10 to 10080")
    end

    it "re-renders the form when the player is at their cap" do
      2.times { FactoryBot.create(:game, created_by: player, status: "running") }

      post games_path, params: { game: valid_game_params }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("which is your limit")
    end
  end

  describe "the page of a game still being set up" do
    it "says so, and offers no reservations yet" do
      sign_in_as(player)
      game = FactoryBot.create(:game, created_by: player, status: "pending", set_up_at: nil)

      get game_path(game)

      expect(response.body).to include("This game is still being set up")
      expect(response.body).not_to include("Reservations</h2>")
    end
  end

  # R-147
  describe "the creator, who is not an admin" do
    let(:game) { FactoryBot.create(:game, created_by: player, status: "running", set_up_at: Time.current) }

    before { sign_in_as(player) }

    it "gets a 404 from every admin page for their game" do
      get admin_game_path(game)
      expect(response).to have_http_status(:not_found)

      get nations_admin_game_path(game)
      expect(response).to have_http_status(:not_found)

      get schedule_admin_game_path(game)
      expect(response).to have_http_status(:not_found)

      post finish_admin_game_path(game), params: { finish: { reason: "mine" } }
      expect(response).to have_http_status(:not_found)
      expect(game.reload).to be_running
    end

    it "can't read their running game's history" do
      expect(game.history_visible_to?(player)).to be(false)
    end
  end
end
