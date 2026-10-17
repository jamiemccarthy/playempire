require "rails_helper"

RSpec.describe "PasswordResets", type: :request do
  describe "POST /password_reset" do
    it "with an unknown email sends nothing and redirects to sent" do
      expect {
        post password_reset_path, params: { email_address: "nobody@example.com" }
      }.not_to change { enqueued_jobs.size }

      expect(response).to redirect_to(sent_password_reset_path)
    end

    it "with a known email enqueues mail, updates the cooldown timestamp, and redirects to sent" do
      user = FactoryBot.create(:user)

      expect {
        post password_reset_path, params: { email_address: user.email_address }
      }.to change { enqueued_jobs.size }.by(1)

      expect(user.reload.last_password_reset_sent_at).to be_present
      expect(response).to redirect_to(sent_password_reset_path)
    end

    it "with a known email cooled down within 3 days sends nothing but redirects the same way" do
      user = FactoryBot.create(:user, last_password_reset_sent_at: 1.day.ago)

      expect {
        post password_reset_path, params: { email_address: user.email_address }
      }.not_to change { enqueued_jobs.size }

      expect(response).to redirect_to(sent_password_reset_path)
    end

    it "with a bad captcha sends nothing but still redirects to sent" do
      allow(RecaptchaVerifier).to receive(:verify).and_return(false)
      user = FactoryBot.create(:user)

      expect {
        post password_reset_path, params: { email_address: user.email_address }
      }.not_to change { enqueued_jobs.size }

      expect(response).to redirect_to(sent_password_reset_path)
    end

    it "with a disabled EmailAddress sends nothing but still redirects to sent" do
      user = FactoryBot.create(:user)
      user.email_address_record.disable!(reason: "bounced")

      expect {
        post password_reset_path, params: { email_address: user.email_address }
      }.not_to change { enqueued_jobs.size }

      expect(response).to redirect_to(sent_password_reset_path)
    end
  end

  describe "GET /password_reset/sent" do
    it "renders the check-your-email page" do
      get sent_password_reset_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /password_reset/edit" do
    it "with a valid token renders the form without consuming it" do
      reset = FactoryBot.create(:password_reset)

      get edit_password_reset_path, params: { secret_token: reset.raw_token }

      expect(response).to have_http_status(:ok)
      expect(reset.reload.consumed_at).to be_nil
    end

    it "with an expired token renders an error" do
      reset = FactoryBot.create(:password_reset)
      reset.update_column(:expires_at, 1.minute.ago)

      get edit_password_reset_path, params: { secret_token: reset.raw_token }

      expect(response).to redirect_to(new_password_reset_path)
    end

    it "is side-effect-free: sessions, consumed_at, and password_digest are unchanged after a GET" do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      session = user.sessions.create!
      reset = FactoryBot.create(:password_reset, user: user)
      original_digest = user.password_digest

      get edit_password_reset_path, params: { secret_token: reset.raw_token }

      expect(Session.exists?(session.id)).to be true
      expect(reset.reload.consumed_at).to be_nil
      expect(user.reload.password_digest).to eq(original_digest)
    end
  end

  describe "PATCH /password_reset" do
    it "with a valid token and password changes it, destroys all sessions, and signs in" do
      user = FactoryBot.create(:user, password: "old_password")
      old_session = user.sessions.create!
      reset = FactoryBot.create(:password_reset, user: user)

      patch password_reset_path, params: {
        secret_token: reset.raw_token, password: "new_password123", password_confirmation: "new_password123"
      }

      expect(user.reload.authenticate("new_password123")).to eq(user)
      expect(Session.exists?(old_session.id)).to be false
      expect(reset.reload.consumed_at).to be_present
      expect(cookies[:session_id]).to be_present
      expect(response).to redirect_to(root_path)
    end

    it "with a bad password re-renders without consuming the token" do
      user = FactoryBot.create(:user)
      reset = FactoryBot.create(:password_reset, user: user)

      patch password_reset_path, params: {
        secret_token: reset.raw_token, password: "short", password_confirmation: "short"
      }

      expect(response).to have_http_status(:unprocessable_content)
      expect(reset.reload.consumed_at).to be_nil
    end

    it "with an expired/consumed token renders an error" do
      user = FactoryBot.create(:user)
      reset = FactoryBot.create(:password_reset, user: user)
      reset.consume!

      patch password_reset_path, params: {
        secret_token: reset.raw_token, password: "new_password123", password_confirmation: "new_password123"
      }

      expect(response).to redirect_to(new_password_reset_path)
    end
  end
end
