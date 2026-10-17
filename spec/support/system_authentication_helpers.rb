module SystemAuthenticationHelpers
  def sign_in_as(user, password: "passwordnjR5ywKTD9IX")
    allow(RecaptchaVerifier).to receive(:verify).and_return(true)
    visit new_session_path
    fill_in "Email address", with: user.email_address
    fill_in "Password", with: password
    click_button "Sign in"
    # Selenium's click returns before the post-login redirect lands; without
    # this wait, a follow-on `visit` races the Set-Cookie response and
    # arrives unauthenticated. Wait for the masthead's Sign out button, which
    # only a signed-in page has, rather than for the sign-in form to go away:
    # see the rails-turbo skill's references/system-specs.md for why.
    return if page.has_button?("Sign out", wait: Capybara.default_max_wait_time)

    # Say which way it went wrong, so a CI failure explains itself from the
    # log: an emptied password field or a flash means the server answered with
    # the form again; a still-filled field and no flash means the submit never
    # left the page.
    field = if page.has_field?("Password", wait: 0)
      find_field("Password").value.present? ? "still filled" : "empty"
    else
      "not on the page"
    end
    flashes = page.all(".pe-flash").map(&:text)
    RSpec::Expectations.fail_with(
      "sign_in_as: no Sign out button at #{page.current_url} after " \
      "#{Capybara.default_max_wait_time}s; password field #{field}; " \
      "flash: #{flashes.empty? ? 'none' : flashes.join(' | ')}"
    )
  end
end

RSpec.configure do |config|
  config.include SystemAuthenticationHelpers, type: :system
end
