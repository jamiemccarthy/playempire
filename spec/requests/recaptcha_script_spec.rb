require "rails_helper"

# The sign-in, sign-up and password-reset pages load Google's reCAPTCHA script
# with the site key, but only where reCAPTCHA is verified (RecaptchaVerifier).
RSpec.describe "Google's reCAPTCHA script", type: :request do
  let(:script) { "recaptcha/api.js?render=site-key-123" }
  let(:pages)  { [ new_session_path, signup_new_path, new_password_reset_path ] }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("RECAPTCHA_SITE_KEY").and_return("site-key-123")
  end

  after { Rails.application.config.x.enable_recaptcha = nil }

  it "is left out of every page while reCAPTCHA is off" do
    pages.each do |path|
      get path
      expect(response.body).not_to include("recaptcha/api.js"), path
    end
  end

  context "while reCAPTCHA is on" do
    before { Rails.application.config.x.enable_recaptcha = true }

    it "is on every page" do
      pages.each do |path|
        get path
        expect(response.body).to include(script), path
      end
    end

    it "is on the sign-in form shown again after a wrong password, with the site key" do
      allow(RecaptchaVerifier).to receive(:verify).and_return(true)

      post session_path, params: { email_address: "nobody@example.com", password: "wrong" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(script)
      expect(response.body).to include('data-recaptcha-site-key-value="site-key-123"')
    end

    it "is on the sign-up form shown again after a wrong secret word, with the site key" do
      post signup_create_path, params: { secret: "wrong", email_address: "new@example.com" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(script)
      expect(response.body).to include('data-recaptcha-site-key-value="site-key-123"')
    end
  end
end
