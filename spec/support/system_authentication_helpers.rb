module SystemAuthenticationHelpers
  # Longer than Capybara.default_max_wait_time: a sign-in can be the first
  # request a CI runner's server answers, and a cold first render may outlast
  # the default wait.
  SIGN_IN_WAIT = 15

  # Signs the browser in by giving it the cookie a sign-in would, which is much
  # quicker than the form. The next `visit` is signed in; the page the browser is
  # on, if any, doesn't change.
  def sign_in_as(user)
    request = ActionDispatch::TestRequest.create
    request.cookie_jar.signed[:session_id] = user.sessions.create!.id
    page.driver.browser.execute_cdp(
      "Network.setCookie",
      name: "session_id", value: CGI.escape(request.cookie_jar[:session_id]),
      url: page.server.base_url, httpOnly: true, sameSite: "Lax"
    )
  end

  # Signs in by filling in the form, for specs about signing in.
  def sign_in_with_form(user, password: "passwordnjR5ywKTD9IX")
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
    return if page.has_button?("Sign out", wait: SIGN_IN_WAIT)

    # Say which way it went wrong, so a CI failure explains itself from the
    # log: an emptied password field or a flash means the server answered with
    # the form again; a still-filled field and no flash means the submit never
    # left the page, or is still waiting for its answer, which Turbo marks by
    # setting aria-busy on the form. Not waiting, with the field still filled,
    # usually means the sign-in redirected to a saved return address that
    # answers with something other than HTML, which Turbo doesn't render (the
    # rails-turbo skill's references/system-specs.md).
    field = if page.has_field?("Password", wait: 0)
      find_field("Password").value.present? ? "still filled" : "empty"
    else
      "not on the page"
    end
    busy = page.has_css?("form[aria-busy='true']", wait: 0) ? "waiting for the server" : "not waiting"
    flashes = page.all(".pe-flash").map(&:text)
    RSpec::Expectations.fail_with(
      "sign_in_with_form: no Sign out button at #{page.current_url} after " \
      "#{SIGN_IN_WAIT}s; password field #{field}; form #{busy}; " \
      "flash: #{flashes.empty? ? 'none' : flashes.join(' | ')}"
    )
  end
end

RSpec.configure do |config|
  config.include SystemAuthenticationHelpers, type: :system
end
