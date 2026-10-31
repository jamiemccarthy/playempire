require "rails_helper"

RSpec.describe "Admin players", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let!(:player) { FactoryBot.create(:user, display_name: "Old Name") }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # R-123
  describe "changing a player's display name" do
    it "gives a non-admin a 404, and leaves the name alone" do
      sign_in_as(FactoryBot.create(:user))

      get admin_users_path
      expect(response).to have_http_status(:not_found)

      patch admin_user_path(player), params: { user: { display_name: "Taken Over" } }
      expect(response).to have_http_status(:not_found)
      expect(player.reload.display_name).to eq("Old Name")
    end

    it "lists every player with a link to change their name" do
      sign_in_as(admin)

      get admin_users_path

      expect(response.body).to include("Old Name").and include(player.email_address)
      expect(response.body).to include(edit_admin_user_path(player))
    end

    it "changes a name the player has already set" do
      sign_in_as(admin)

      patch admin_user_path(player), params: { user: { display_name: "  New   Name " } }

      expect(response).to redirect_to(admin_users_path)
      expect(player.reload.display_name).to eq("New Name")
    end

    it "clears a name, so the player chooses again" do
      sign_in_as(admin)

      patch admin_user_path(player), params: { user: { display_name: "" } }

      expect(player.reload.display_name).to be_nil
      follow_redirect!
      expect(response.body).to include("Display name cleared.")
    end

    it "applies the account page's checks" do
      FactoryBot.create(:user, display_name: "Someone Else")
      sign_in_as(admin)

      patch admin_user_path(player), params: { user: { display_name: "someone else" } }
      expect(response).to have_http_status(:unprocessable_content)

      patch admin_user_path(player), params: { user: { display_name: "Deity" } }
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("reserved")

      expect(player.reload.display_name).to eq("Old Name")
    end
  end
end
