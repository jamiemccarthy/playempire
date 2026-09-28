require "rails_helper"

RSpec.describe "Homepage", type: :request do
  describe "while the launch flag is off" do
    before { Flipper.disable(:f202608_launched) }

    it "renders the coming-soon page at the root" do
      get "/"

      expect(response).to have_http_status(:ok)
      # Match the gate page's own container class rather than its wording. The
      # copy is marketing text and will be rewritten; the class is what the
      # stylesheet and any future gate template both key on.
      expect(response.body).to include("pe-gate")
    end

    it "offers no sign-up or sign-in while the gate is down (AJ1)" do
      get "/"

      expect(response.body).to include("nothing to sign up for yet")
      expect(response.body).to_not include("Create an account")
      expect(response.body).to_not include("Sign in")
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

    it "offers a signed-out visitor sign-up and sign-in, dropping the gate copy (AJ1)" do
      get "/"

      expect(response.body).to include("Create an account")
      expect(response.body).to include("/signup/new")
      expect(response.body).to include("Sign in")
      expect(response.body).to include("/session/new")
      expect(response.body).to_not include("nothing to sign up for yet")
      expect(response.body).to_not include("Not open yet")
    end
  end
end
