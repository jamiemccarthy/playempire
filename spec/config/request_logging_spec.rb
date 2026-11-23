require "rails_helper"

# Rails' "Completed #action" line is the only line logged per request in
# production, so it has to carry what Thruster's request line would have.
RSpec.describe "Request logging", type: :request do
  let(:deploy) { YAML.load_file(Rails.root.join("config/deploy.yml")) }

  it "turns Thruster's request lines off" do
    env = deploy.dig("env", "clear")

    expect(env["THRUSTER_LOG_REQUESTS"]).to be(false)
  end

  it "puts the client address and user agent on the Completed line" do
    payloads = []
    callback = ->(event) { payloads << event.payload }
    browser = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    ActiveSupport::Notifications.subscribed(callback, "process_action.action_controller") do
      get "/", headers: { "HTTP_USER_AGENT" => browser, "REMOTE_ADDR" => "203.0.113.7" }
    end

    expect(payloads.last).to include(remote_addr: "203.0.113.7", user_agent: browser)
  end
end
