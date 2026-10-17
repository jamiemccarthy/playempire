require "rails_helper"

RSpec.describe "Debug::Sessions", type: :request do
  describe "in development" do
    before { allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new("development")) }

    it "responds when the request is local" do
      get debug_session_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "outside development" do
    it "404s for an unauthenticated request" do
      get debug_session_path
      expect(response).to have_http_status(:not_found)
    end

    it "404s for an authenticated user without the flag" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      get debug_session_path

      expect(response).to have_http_status(:not_found)
    end

    it "responds for an authenticated user with the flag enabled" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      Flipper.enable(:debug_session, user)
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }

      get debug_session_path

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["auth"]["signed_in"]).to be true
      expect(body["auth"]["current_user"]).not_to have_key("password_digest")
    end
  end
end
