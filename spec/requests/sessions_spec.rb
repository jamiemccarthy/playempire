require "rails_helper"

RSpec.describe "Sessions", type: :request do
  describe "GET /session/new" do
    it "renders the form" do
      get new_session_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /session" do
    it "with valid credentials signs in and redirects to the games list" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")

      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      expect(response).to redirect_to(games_path)
      expect(cookies[:session_id]).to be_present
    end

    it "is case-insensitive for email" do
      user = FactoryBot.create(:user, email_address: "user@example.com", password: "passwordnjR5ywKTD9IX")

      post session_path, params: { email_address: "USER@Example.com", password: "passwordnjR5ywKTD9IX" }

      expect(response).to redirect_to(games_path)
    end

    it "with a bad password re-renders with a generic message and no session" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")

      post session_path, params: { email_address: user.email_address, password: "wrong" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("incorrect")
      expect(cookies[:session_id]).to be_blank
    end

    it "with an unknown email gives the same generic message and creates no EmailAddress" do
      expect {
        post session_path, params: { email_address: "nobody@example.com", password: "whatever" }
      }.not_to change(EmailAddress, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("incorrect")
    end

    it "with a disabled EmailAddress and correct password gives the same generic message" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      user.email_address_record.disable!(reason: "bounced")

      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("incorrect")
      expect(cookies[:session_id]).to be_blank
    end

    it "with a bad captcha re-renders with a captcha error" do
      allow(RecaptchaVerifier).to receive(:verify).and_return(false)
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")

      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("reCAPTCHA")
    end
  end

  describe "where signing in lands after a signed-out request" do
    let(:user) { FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX") }
    let(:game) { FactoryBot.create(:game, name: "alpha") }

    def sign_in
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
    end

    it "returns to a page that was loaded signed out" do
      get game_play_path(game), headers: { "Accept" => "text/html" }
      expect(response).to redirect_to(new_session_path)

      sign_in

      expect(response).to redirect_to(game_play_path(game))
    end

    it "ignores a signed-out JSON fetch, such as the command help pane's" do
      get game_command_help_path(game, input: "move"), headers: { "Accept" => "application/json" }
      expect(response).to redirect_to(new_session_path)

      sign_in

      expect(response).to redirect_to(games_path)
    end

    it "ignores a signed-out Turbo frame load, such as a pane refreshing" do
      get game_map_path(game), headers: { "Accept" => "text/html", "Turbo-Frame" => "map-pane" }
      expect(response).to redirect_to(new_session_path)

      sign_in

      expect(response).to redirect_to(games_path)
    end

    it "does not let a later fetch replace the page that was loaded" do
      get game_play_path(game), headers: { "Accept" => "text/html" }
      get game_command_help_path(game, input: "move"), headers: { "Accept" => "application/json" }

      sign_in

      expect(response).to redirect_to(game_play_path(game))
    end
  end

  describe "DELETE /session" do
    it "destroys the session and redirects to /logout" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      expect { delete session_path }.to change(Session, :count).by(-1)
      expect(response).to redirect_to(logout_path)
    end
  end

  describe "GET /logout" do
    it "renders the friendly destroyed page even when signed out" do
      get logout_path
      expect(response).to have_http_status(:ok)
    end

    it "terminates the session when authenticated (direct navigation / bookmark case)" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      expect { get logout_path }.to change(Session, :count).by(-1)
    end
  end

  describe "auth-forbidden: already signed in" do
    it "redirects GET /session/new and POST /session to root" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      get new_session_path
      expect(response).to redirect_to(root_path)

      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
      expect(response).to redirect_to(root_path)
    end
  end
end
