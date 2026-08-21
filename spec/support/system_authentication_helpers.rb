module SystemAuthenticationHelpers
  def sign_in_as(user, password: "password123")
    allow(RecaptchaVerifier).to receive(:verify).and_return(true)
    visit new_session_path
    robust_fill_in "Email address", with: user.email_address
    robust_fill_in "Password", with: password
    js_click_button "Sign in"
    # Selenium's click returns before the post-login redirect lands; without
    # this wait, a follow-on `visit` races the Set-Cookie response and
    # arrives unauthenticated.
    expect(page).to have_no_field("Password", wait: Capybara.default_max_wait_time)
  end
end

RSpec.configure do |config|
  config.include SystemAuthenticationHelpers, type: :system
end
