require "rails_helper"

RSpec.describe "Signup, signin, and password reset", type: :system do
  before { allow(RecaptchaVerifier).to receive(:verify).and_return(true) }

  def last_mail_url
    mail = ActionMailer::Base.deliveries.last
    mail.html_part.body.to_s[%r{https?://[^\s"]+}]
  end

  it "walks a new user from signup through to a signed-in session" do
    visit signup_new_path
    robust_fill_in "Secret word", with: ENV.fetch("SIGNUP_SHARED_SECRET")
    robust_fill_in "Email address", with: "browser-test@example.com"

    js_click_button "Send verification email"
    # Sync point: the click just fires a real HTTP request over Selenium, so
    # this wait proves the server finished handling it (and therefore that
    # any deferred mail job has actually landed in the queue) before we try
    # to drain and perform it.
    expect(page).to have_text("check your email")
    perform_enqueued_jobs

    verify_url = last_mail_url
    expect(verify_url).to include("secret_token=")

    visit verify_url
    expect(page).to have_text("Set your password")

    robust_fill_in "Password", with: "password123"
    robust_fill_in "Confirm password", with: "password123"
    js_click_button "Create account"

    expect(page).to have_no_field("Password")
    expect(User.find_by(email_address_id: EmailAddress.lookup("browser-test@example.com").id)).to be_present
  end

  it "signs an existing user in and out" do
    user = FactoryBot.create(:user, email_address: "signin-test@example.com", password: "password123")

    sign_in_as(user)
    expect(user.sessions.count).to eq(1)

    # No protected page exists yet to host a visible sign-out control, so
    # this exercises the same path a bookmark/typed-URL visit to /logout
    # would take: a GET there is idempotent and signs out any authenticated
    # session (see SessionsController#destroyed).
    visit logout_path
    expect(page).to have_text("signed out")
    expect(user.sessions.count).to eq(0)
  end

  it "resets a forgotten password end to end" do
    user = FactoryBot.create(:user, email_address: "reset-test@example.com", password: "old_password1")

    visit new_password_reset_path
    robust_fill_in "Email address", with: user.email_address

    js_click_button "Send reset link"
    expect(page).to have_text("check your email")
    perform_enqueued_jobs

    reset_url = last_mail_url
    expect(reset_url).to include("secret_token=")

    visit reset_url
    expect(page).to have_text("Choose a new password")

    robust_fill_in "New password", with: "new_password123"
    robust_fill_in "Confirm new password", with: "new_password123"
    js_click_button "Reset password"

    expect(page).to have_no_field("New password")
    expect(user.reload.authenticate("new_password123")).to eq(user)
  end
end
