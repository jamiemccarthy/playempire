require "rails_helper"

# R-42
RSpec.describe "Snapshots", type: :request do
  let(:game) { FactoryBot.create(:game, status: "running") }
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:player) { FactoryBot.create(:user) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  before do
    # The launch gate is down by default in test. Disable it so the request
    # reaches the controller.
    Flipper.enable(:f202608_launched)
  end

  describe "GET /games/:game_name/snapshots" do
    it "returns 404 for a non-admin when the game is running" do
      sign_in_as(player)
      get game_snapshots_path(game)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 200 for an admin when the game is running" do
      sign_in_as(admin)
      get game_snapshots_path(game)

      expect(response).to have_http_status(:ok)
    end

    it "returns 200 for anyone when the game is finished" do
      game.update!(status: "finished", finished_at: Time.current)
      sign_in_as(player)
      get game_snapshots_path(game)

      expect(response).to have_http_status(:ok)
    end

    it "returns 200 for an unauthenticated visitor when the game is finished" do
      game.update!(status: "finished", finished_at: Time.current)
      get game_snapshots_path(game)

      expect(response).to have_http_status(:ok)
    end

    it "returns 404 for an unauthenticated visitor when the game is running" do
      get game_snapshots_path(game)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /games/:game_name/snapshots/:turn" do
    it "returns 404 for a non-admin when the game is running" do
      sign_in_as(player)
      get game_snapshot_path(game, 1)

      expect(response).to have_http_status(:not_found)
    end

    it "returns 200 for an admin when the game is running" do
      sign_in_as(admin)
      # No snapshot exists, but the page should still render (showing "no
      # snapshot exists")
      get game_snapshot_path(game, 1)

      expect(response).to have_http_status(:ok)
    end

    it "returns 200 for anyone when the game is finished" do
      game.update!(status: "finished", finished_at: Time.current)
      sign_in_as(player)
      get game_snapshot_path(game, 1)

      expect(response).to have_http_status(:ok)
    end
  end
end
