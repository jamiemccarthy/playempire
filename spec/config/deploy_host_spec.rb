require "rails_helper"

# The server's address is a setting, so that this repository doesn't say where
# the site is behind Cloudflare.
RSpec.describe "The address Kamal deploys to", type: :config do
  let(:template) { Rails.root.join("config/deploy.yml").read }

  it "is DEPLOY_HOST for every role" do
    original = ENV["DEPLOY_HOST"]
    ENV["DEPLOY_HOST"] = "203.0.113.9"
    servers = YAML.safe_load(ERB.new(template, trim_mode: "-").result).fetch("servers")

    expect(servers.keys).to include("web", "gateway", "game-containers")
    expect(servers.values.map { |role| role.fetch("hosts") }).to all(eq([ "203.0.113.9" ]))
  ensure
    ENV["DEPLOY_HOST"] = original
  end

  it "is not written in deploy.yml" do
    expect(template).not_to match(/\b\d{1,3}(\.\d{1,3}){3}\b/)
  end
end
