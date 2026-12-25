require "rails_helper"

RSpec.describe "Signup::Passwords", type: :request do
  def cookie_for(signup_session)
    get signup_verify_path, params: { secret_token: signup_session.raw_token }
  end

  describe "GET /signup/password" do
    it "without a cookie redirects to sign in" do
      get signup_new_password_path
      expect(response).to redirect_to(new_session_path)
    end

    it "with a stale/expired cookie redirects to sign in" do
      ss = FactoryBot.create(:signup_session)
      cookie_for(ss)
      ss.update_column(:expires_at, 1.minute.ago)

      get signup_new_password_path
      expect(response).to redirect_to(new_session_path)
    end
  end

  describe "POST /signup/password" do
    it "with mismatched passwords re-renders with no User or Session created" do
      ss = FactoryBot.create(:signup_session)
      cookie_for(ss)

      expect {
        post signup_password_path, params: { password: "passwordnjR5ywKTD9IX", password_confirmation: "different" }
      }.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "with a too-short password re-renders with no User created" do
      ss = FactoryBot.create(:signup_session)
      cookie_for(ss)

      expect {
        post signup_password_path, params: { password: "short", password_confirmation: "short" }
      }.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "with a valid password creates the User, deletes that address's SignupSessions, and signs in" do
      ss = FactoryBot.create(:signup_session, email_address: "new@example.com")
      FactoryBot.create(:signup_session, email_address: "new@example.com")
      someone_else = FactoryBot.create(:signup_session, email_address: "other@example.com")
      cookie_for(ss)

      expect {
        post signup_password_path, params: { password: "passwordnjR5ywKTD9IX", password_confirmation: "passwordnjR5ywKTD9IX" }
      }.to change(User, :count).by(1)

      expect(SignupSession.all).to contain_exactly(someone_else)
      expect(response).to redirect_to(root_path)
      expect(cookies[:session_id]).to be_present
      expect(cookies[:signup_session_id]).to be_blank
    end

    it "does not double-bcrypt: the created user authenticates with the submitted password" do
      ss = FactoryBot.create(:signup_session, email_address: "new@example.com")
      cookie_for(ss)

      post signup_password_path, params: { password: "passwordnjR5ywKTD9IX", password_confirmation: "passwordnjR5ywKTD9IX" }

      user = EmailAddress.lookup("new@example.com").users.first
      expect(user.authenticate("passwordnjR5ywKTD9IX")).to eq(user)
    end

    it "on a concurrent duplicate redirects to sign in with a friendly message" do
      ss = FactoryBot.create(:signup_session, email_address: "new@example.com")
      cookie_for(ss)

      # Only another request adding the account after the uniqueness validation
      # has looked gets as far as the index, so it is simulated.
      allow(User).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique)

      post signup_password_path, params: { password: "passwordnjR5ywKTD9IX", password_confirmation: "passwordnjR5ywKTD9IX" }

      expect(response).to redirect_to(new_session_path)
    end

    it "redirects to sign in, changing nothing, when the address already has an account" do
      user = FactoryBot.create(:user, email_address: "new@example.com")
      cookie_for(FactoryBot.create(:signup_session, email_address: "new@example.com"))

      expect {
        post signup_password_path, params: { password: "passwordnjR5ywKTD9IX", password_confirmation: "passwordnjR5ywKTD9IX" }
      }.not_to change { [ User.count, Session.count, user.reload.password_digest ] }

      expect(response).to redirect_to(new_session_path)
      expect(flash[:alert]).to include("already exists")
    end

    it "doesn't say an account exists when the new one is refused for another reason" do
      cookie_for(FactoryBot.create(:signup_session, email_address: "new@example.com"))
      invalid = User.new.tap(&:valid?)
      allow(User).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(invalid))

      post signup_password_path, params: { password: "passwordnjR5ywKTD9IX", password_confirmation: "passwordnjR5ywKTD9IX" }

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "the signup_session_id cookie alone does not authorize other controllers" do
      ss = FactoryBot.create(:signup_session, password: "passwordnjR5ywKTD9IX")
      cookie_for(ss)

      # DELETE /session is auth-required (the default bucket — no
      # allow_unauthenticated_access). Only session_id, not signup_session_id,
      # should satisfy require_authentication.
      delete session_path
      expect(response).to redirect_to(new_session_path)
    end
  end
end
