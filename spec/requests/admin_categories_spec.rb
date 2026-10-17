require "rails_helper"

# Admin-managed forum categories. The public forum reads categories
# signed out; creating and removing them is an admin action under /admin,
# gated by Admin::BaseController so a non-admin gets 404.
RSpec.describe "Admin forum categories", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:non_admin) { FactoryBot.create(:user) }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  describe "access" do
    it "gives a signed-in non-admin a 404, not a working page" do
      sign_in_as(non_admin)

      get admin_categories_path

      expect(response).to have_http_status(:not_found)
    end

    it "serves the categories page to an admin" do
      sign_in_as(admin)

      get admin_categories_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe "creating a category" do
    it "adds a category for an admin" do
      sign_in_as(admin)

      expect {
        post admin_categories_path, params: { forum_category: { name: "Strategy" } }
      }.to change(ForumCategory, :count).by(1)

      expect(response).to redirect_to(admin_categories_path)
      expect(ForumCategory.last.name).to eq("Strategy")
    end

    it "refuses a blank name without creating anything" do
      sign_in_as(admin)

      expect {
        post admin_categories_path, params: { forum_category: { name: "   " } }
      }.not_to change(ForumCategory, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "removing a category" do
    it "destroys the category and its threads for an admin" do
      category = ForumCategory.create!(name: "AARs")
      thread = ForumThread.create!(category: category, author: admin, title: "Season one")
      sign_in_as(admin)

      expect {
        delete admin_category_path(category)
      }.to change(ForumCategory, :count).by(-1)

      expect(ForumThread.where(id: thread.id)).to be_empty
      expect(response).to redirect_to(admin_categories_path)
    end
  end
end
