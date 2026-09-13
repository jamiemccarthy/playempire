require "rails_helper"

RSpec.describe "Admin", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:non_admin) { FactoryBot.create(:user) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "password123" }
  end

  describe "access control" do
    it "lets an admin reach /admin" do
      sign_in_as(admin)
      get admin_root_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Admin")
    end

    it "returns 404 for a signed-in non-admin" do
      sign_in_as(non_admin)
      get admin_root_path

      expect(response).to have_http_status(:not_found)
    end

    it "redirects to sign in for an unauthenticated visitor" do
      get admin_root_path

      expect(response).to redirect_to(new_session_path)
    end

    it "returns 404 for a non-admin while the launch gate is down" do
      # The launch gate is down by default in test (Flipper flag off).
      # Development is exempt, but test is not development.
      sign_in_as(non_admin)
      get admin_root_path

      expect(response).to have_http_status(:not_found)
    end

    it "lets an admin through while the launch gate is down" do
      sign_in_as(admin)
      get admin_root_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe "admin games index" do
    it "lists games" do
      FactoryBot.create(:game, name: "alpha")
      sign_in_as(admin)

      get admin_games_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("alpha")
    end

    it "returns 404 for a non-admin" do
      sign_in_as(non_admin)

      get admin_games_path

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "new game form" do
    it "shows the form to an admin" do
      sign_in_as(admin)

      get new_admin_game_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("New game")
    end

    it "returns 404 for a non-admin" do
      sign_in_as(non_admin)

      get new_admin_game_path

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "show game" do
    it "shows game details" do
      game = FactoryBot.create(:game, name: "alpha", container_name: "playempire-game-1")
      sign_in_as(admin)

      get admin_game_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("alpha")
    end

    it "returns 404 for a non-admin" do
      game = FactoryBot.create(:game, name: "alpha")
      sign_in_as(non_admin)

      get admin_game_path(game)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "destroy game" do
    it "returns 404 for a non-admin" do
      game = FactoryBot.create(:game, name: "alpha")
      sign_in_as(non_admin)

      delete admin_game_path(game)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "mission_control-jobs" do
    it "is reachable for an admin" do
      sign_in_as(admin)

      get "/admin/jobs"

      expect(response).to have_http_status(:ok)
    end

    it "returns 404 for a non-admin" do
      sign_in_as(non_admin)

      get "/admin/jobs"

      expect(response).to have_http_status(:not_found)
    end

    it "redirects to sign in for an unauthenticated visitor" do
      get "/admin/jobs"

      expect(response).to redirect_to(%r{/session/new\z})
    end
  end
end
