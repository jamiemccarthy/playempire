require "rails_helper"

# Guards the production network layout, which nothing else in the suite runs:
# game containers join EMPIRE_CONTAINER_NETWORK, the gateway joins it as a
# second network, .kamal/hooks/pre-app-boot creates it with no route off it
# and no host address on it, and nothing else is on it, the socket proxy least
# of all.
# R-85
RSpec.describe "The production game network" do
  let(:deploy) { YAML.load_file(Rails.root.join("config/deploy.yml")) }
  let(:hook) { Rails.root.join(".kamal/hooks/pre-app-boot") }
  let(:network) { deploy.dig("env", "clear", "EMPIRE_CONTAINER_NETWORK") }

  it "is a network of its own, not the kamal network every role and accessory is on" do
    expect(network).to be_present
    expect(network).not_to eq("kamal")
  end

  it "is joined by the gateway role" do
    expect(deploy.dig("servers", "gateway", "options", "network")).to eq(network)
  end

  it "is joined by no other role and no accessory" do
    others = deploy.fetch("servers").except("gateway").values + deploy.fetch("accessories", {}).values

    others.each do |entry|
      expect(entry.dig("options", "network")).not_to eq(network)
    end
  end

  it "is created by the pre-app-boot hook as an internal network with no host address" do
    expect(hook).to be_executable
    expect(hook.read).to include("NETWORK=#{network}\n")
    expect(hook.read).to include("INHIBIT=com.docker.network.bridge.inhibit_ipv4\n")
    expect(hook.read).to include('docker network create --internal --opt "$INHIBIT=true" "$NETWORK"')
  end
end
