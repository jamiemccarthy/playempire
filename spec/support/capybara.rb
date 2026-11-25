require "capybara/rspec"
require "selenium-webdriver"

Capybara.register_driver :headless_chrome do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument("--headless=new")
  options.add_argument("--no-sandbox")
  options.add_argument("--disable-dev-shm-usage")
  options.add_argument("--window-size=1400,1400")
  # Signing in with a breached username/password pair (such as
  # "user2@example.com" / "password123") makes Chrome open its "Change your
  # password" dialog over the tab. Headless, the dialog is invisible, but the
  # tab ignores all keyboard and mouse input until a navigation to a
  # different site closes it. The user factory's random credentials are the
  # second layer, for when Chrome doesn't honor this preference. See the
  # rails-turbo skill, references/system-specs.md.
  options.add_preference("profile.password_manager_leak_detection", false)

  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
end

# Capybara 3.40.0 ends each spec's reset by clearing storage with
# Storage.clearDataForOrigin(origin: "*"), which Chrome 158 rejects ("* is not
# a valid URL"), failing every spec that opened a browser. This clears all
# cookies, then the test server's own origin. Remove it once a Capybara release
# stops sending "*" — see the rails-turbo skill, references/system-specs.md.
module ChromeResetWithoutWildcardOrigin
  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    server = Capybara.current_session.server
    super(cmd, params.merge(origin: server.base_url)) if server
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeResetWithoutWildcardOrigin)

Capybara.javascript_driver = :headless_chrome
Capybara.default_driver = :rack_test
Capybara.default_max_wait_time = 5
Capybara.server_host = "127.0.0.1"

RSpec.configure do |config|
  config.before(:each, type: :system) do
    driven_by :headless_chrome

    # config/environments/test.rb pins default_url_options to the static
    # host "example.com" (Rails' own default) — fine for request specs,
    # which never resolve a URL over the network, but a mailer link built
    # from it sends the real Selenium-driven Chrome off to the actual
    # external example.com instead of Capybara's local test server. Point
    # both the router and Action Mailer at the server Capybara actually
    # started for this session.
    host = Capybara.current_session.server.host
    port = Capybara.current_session.server.port
    Rails.application.routes.default_url_options[:host] = host
    Rails.application.routes.default_url_options[:port] = port
    ActionMailer::Base.default_url_options = { host: host, port: port }
  end
end
