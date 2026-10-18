require "rails_helper"

# Guards who has Docker access in production, which nothing else in the suite
# runs: the game-containers role is the only thing with the Docker socket, and
# only the web role besides it holds the secret that lets a caller ask it for
# anything (D-20).
# R-89
RSpec.describe "Docker access in production" do
  let(:deploy) { YAML.load_file(Rails.root.join("config/deploy.yml")) }
  let(:roles) { deploy.fetch("servers") }
  let(:service) { roles.fetch("game-containers") }

  def secrets_of(entry) = Array(entry.dig("env", "secret"))

  it "mounts the Docker socket into the game-containers role and nothing else" do
    expect(service.dig("options", "volume")).to eq("/var/run/docker.sock:/var/run/docker.sock")

    others = roles.except("game-containers").values + deploy.fetch("accessories", {}).values
    others.each do |entry|
      expect(entry.to_s).not_to include("docker.sock")
    end
    expect(Array(deploy["volumes"]).join).not_to include("docker.sock")
  end

  it "points nothing at a Docker daemon over the network" do
    [ deploy, *roles.values ].each do |entry|
      expect(entry.dig("env", "clear").to_h).not_to have_key("DOCKER_HOST")
    end
  end

  it "gives the service's secret to web and game-containers only" do
    expect(secrets_of(roles.fetch("web"))).to include("GAME_CONTAINERS_SECRET")
    expect(secrets_of(service)).to include("GAME_CONTAINERS_SECRET")
    expect(secrets_of(deploy)).not_to include("GAME_CONTAINERS_SECRET")
    expect(secrets_of(roles.fetch("gateway"))).not_to include("GAME_CONTAINERS_SECRET")
  end

  it "runs the service off the internet, with no capabilities and no new privileges" do
    expect(service["proxy"]).to be(false)
    expect(service.dig("options", "cap-drop")).to eq("ALL")
    expect(service.dig("options", "security-opt")).to eq("no-new-privileges")
  end
end
