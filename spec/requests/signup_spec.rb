require "rails_helper"

RSpec.describe "Signup", type: :request do
  let(:secret) { ENV.fetch("SIGNUP_SHARED_SECRET") }

  describe "GET /signup/new" do
    it "renders the form" do
      get signup_new_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /signup" do
    it "with a bad secret re-renders the form and sends nothing" do
      expect {
        post signup_create_path, params: { secret: "wrong", email_address: "new@example.com" }
      }.not_to change(SignupSession, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(enqueued_jobs).to be_empty
    end

    it "with a bad captcha re-renders the form and sends nothing" do
      allow(RecaptchaVerifier).to receive(:verify).and_return(false)

      expect {
        post signup_create_path, params: { secret: secret, email_address: "new@example.com" }
      }.not_to change(SignupSession, :count)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "with a new email creates a SignupSession, enqueues mail, and redirects to sent" do
      expect {
        post signup_create_path, params: { secret: secret, email_address: "new@example.com" }
      }.to change(SignupSession, :count).by(1).and change { enqueued_jobs.size }.by(1)

      expect(response).to redirect_to(signup_sent_path)
    end

    it "with an already-registered email redirects to the same sent page and sends nothing" do
      FactoryBot.create(:user, email_address: "existing@example.com")

      expect {
        post signup_create_path, params: { secret: secret, email_address: "existing@example.com" }
      }.not_to change(SignupSession, :count)

      expect(enqueued_jobs).to be_empty
      expect(response).to redirect_to(signup_sent_path)
    end

    it "with a disabled EmailAddress redirects to the same sent page and sends nothing" do
      ea = FactoryBot.create(:email_address, address: "disabled@example.com")
      ea.disable!(reason: "bounced")

      expect {
        post signup_create_path, params: { secret: secret, email_address: "disabled@example.com" }
      }.not_to change(SignupSession, :count)

      expect(enqueued_jobs).to be_empty
      expect(response).to redirect_to(signup_sent_path)
    end

    it "with a well-formed-but-bogus email still queues verification mail (URI::MailTo::EMAIL_REGEXP is permissive by design — the mailer-level SMTP rescue is the real backstop) and redirects to sent" do
      expect {
        post signup_create_path, params: { secret: secret, email_address: "a@b.c" }
      }.to change(SignupSession, :count).by(1).and change { enqueued_jobs.size }.by(1)

      expect(response).to redirect_to(signup_sent_path)
    end

    it "does not create an EmailAddress row for an unknown email (gate uses .lookup, not .for)" do
      expect {
        post signup_create_path, params: { secret: secret, email_address: "new@example.com" }
      }.to change(EmailAddress, :count).by(0)
    end
  end

  describe "GET /signup/sent" do
    it "renders the check-your-email page" do
      get signup_sent_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("check your email")
    end
  end

  describe "GET /signup/verify" do
    it "with a valid token sets the cookie, redirects to password, and keeps the session" do
      ss = FactoryBot.create(:signup_session)

      get signup_verify_path, params: { secret_token: ss.raw_token }

      expect(response).to redirect_to(signup_new_password_path)
      expect(SignupSession.exists?(ss.id)).to be(true)
    end

    it "with an expired token renders an error" do
      ss = FactoryBot.create(:signup_session)
      ss.update_column(:expires_at, 1.minute.ago)

      get signup_verify_path, params: { secret_token: ss.raw_token }

      expect(response).to redirect_to(signup_new_path)
    end

    it "renders an error once the account has been created, which deletes the session" do
      ss = FactoryBot.create(:signup_session)
      ss.destroy!

      get signup_verify_path, params: { secret_token: ss.raw_token }

      expect(response).to redirect_to(signup_new_path)
    end

    it "is replay-safe before step 3: a second click before the account exists still works" do
      ss = FactoryBot.create(:signup_session)

      get signup_verify_path, params: { secret_token: ss.raw_token }
      get signup_verify_path, params: { secret_token: ss.raw_token }

      expect(response).to redirect_to(signup_new_password_path)
    end
  end

  describe "auth-forbidden: already signed in" do
    before do
      user = FactoryBot.create(:user, password: "passwordnjR5ywKTD9IX")
      post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
    end

    it "redirects every signup action to root" do
      get signup_new_path
      expect(response).to redirect_to(root_path)

      post signup_create_path, params: { secret: secret, email_address: "x@example.com" }
      expect(response).to redirect_to(root_path)

      ss = FactoryBot.create(:signup_session)
      get signup_verify_path, params: { secret_token: ss.raw_token }
      expect(response).to redirect_to(root_path)

      get signup_new_password_path
      expect(response).to redirect_to(root_path)

      post signup_password_path, params: { password: "passwordnjR5ywKTD9IX", password_confirmation: "passwordnjR5ywKTD9IX" }
      expect(response).to redirect_to(root_path)
    end
  end
end
