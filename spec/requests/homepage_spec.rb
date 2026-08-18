require "rails_helper"

RSpec.describe "Homepage", type: :request do
  describe "while the launch flag is off" do
    it "renders the coming-soon page at the root" do
      get "/"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Coming soon")
    end

    # Kamal marks a deploy unhealthy if /up stops answering, so the gate must
    # not reach it. It doesn't, because Rails::HealthController descends from
    # ActionController::Base rather than ApplicationController.
    it "leaves the health check reachable" do
      get "/up"

      expect(response).to have_http_status(:ok)
    end
  end

  describe "once the launch flag is on" do
    before { Flipper.enable(:f202608_launched) }

    it "serves the root through the normal controller action" do
      get "/"

      expect(response).to have_http_status(:ok)
    end
  end
end
