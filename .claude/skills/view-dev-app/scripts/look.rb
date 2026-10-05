# Visits pages of the running development server in headless Chrome and saves,
# for each page, a screenshot, the rendered HTML, and a text summary.
#
#   bin/rails runner .claude/skills/view-dev-app/scripts/look.rb OUT_DIR PATH [PATH ...]
#
# Environment variables, all optional:
#   AS_USER   email address of the user to sign in as; omit to stay signed out
#   WAIT_FOR  CSS selector that appears once the page has finished loading
#   BASE_URL  default http://localhost:<port>, the PORT fallback in config/puma.rb
#   WINDOW    default 1400x1000
#
# Signing in creates a real Session row for that user in the development
# database, marked with MARKER as its user agent, and deletes it at the end.
# Rows left by an interrupted run are deleted at the start of the next one.
require "capybara"
require "selenium-webdriver"
require "fileutils"
require "net/http"

MARKER = "view-dev-app script".freeze

out_dir, *paths = ARGV
abort "usage: bin/rails runner #{__FILE__} OUT_DIR PATH [PATH ...]" if out_dir.nil? || paths.empty?

web_port = Rails.root.join("config/puma.rb").read[/ENV\.fetch\(\s*["']PORT["']\s*,\s*(\d+)/, 1] || "3000"
base_url = ENV.fetch("BASE_URL", "http://localhost:#{web_port}")
base = URI(base_url)
width, height = ENV.fetch("WINDOW", "1400x1000").split("x").map(&:to_i)
FileUtils.mkdir_p(out_dir)

begin
  Net::HTTP.get_response(base)
rescue Errno::ECONNREFUSED
  abort "Nothing is answering at #{base_url}. Start the dev server (bin/dev) first."
end

# Several projects can share this machine, so check that the server listening
# here was started from this checkout. Signing in to another project's server
# would create the Session row here and send its cookie there.
if %w[localhost 127.0.0.1].include?(base.host)
  pid = `lsof -ti tcp:#{base.port} -sTCP:LISTEN`.split.first
  cwd = pid && `lsof -a -p #{pid} -d cwd -Fn`.lines.find { |l| l.start_with?("n") }&.delete_prefix("n")&.strip
  if cwd && File.realpath(cwd) != File.realpath(Rails.root)
    abort "The server on port #{base.port} was started from #{cwd}, not #{Rails.root}. " \
          "Start this app's dev server (bin/dev) and pass its address as BASE_URL if it isn't on port #{web_port}."
  end
end

auth_session = nil
cookie_value = nil

if (email = ENV["AS_USER"].presence)
  unless defined?(Session) && Session.reflect_on_association(:user)
    abort "AS_USER was given, but this app has no Session model belonging to a user. " \
          "See the rails-authentication skill; until then, run signed out."
  end

  marked = Session.column_names.include?("user_agent")
  Session.where(user_agent: MARKER).delete_all if marked

  # Addresses live encrypted in EmailAddress, found by keyed HMAC; User has no
  # email_address column to query.
  user = EmailAddress.lookup(email)&.users&.first or abort "No user with email address #{email.inspect}"
  auth_session = user.sessions.create!(marked ? { user_agent: MARKER } : {})

  # Sign the id exactly as the app does, so the server accepts the cookie.
  request = ActionDispatch::Request.new(
    Rails.application.env_config.merge("HTTP_HOST" => "#{base.host}:#{base.port}")
  )
  request.cookie_jar.signed[:session_id] = auth_session.id
  cookie_value = request.cookie_jar[:session_id]
end

begin
  Capybara.register_driver(:view_dev_app) do |app|
    options = Selenium::WebDriver::Chrome::Options.new
    options.add_argument("--headless=new")
    options.add_argument("--window-size=#{width},#{height}")
    Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
  end
  browser = Capybara::Session.new(:view_dev_app)

  if cookie_value
    # A browser only accepts a cookie for an origin it has already visited.
    browser.visit(base_url)
    browser.driver.browser.manage.add_cookie(name: "session_id", value: cookie_value, path: "/")
  end

  paths.each_with_index do |path, i|
    browser.visit(URI.join(base_url, path).to_s)
    browser.find(ENV["WAIT_FOR"], wait: 30) if ENV["WAIT_FOR"].present?

    stem = File.join(out_dir, format("%02d-%s", i + 1, path.gsub(/[^a-z0-9]+/i, "-").delete_prefix("-").presence || "root"))
    browser.save_screenshot("#{stem}.png")
    File.write("#{stem}.html", browser.html)

    puts "== #{path}"
    puts "   landed on: #{browser.current_url}"
    puts "   title:     #{browser.title}"
    puts "   files:     #{stem}.png, #{stem}.html"
    puts "              (read the .png only if you're an Anthropic model that accepts images; otherwise use the text below and the .html)"
    puts browser.find("body").text.lines.map(&:strip).reject(&:empty?).first(40).map { |l| "   | #{l}" }
  end
ensure
  browser&.quit
  auth_session&.destroy
end
