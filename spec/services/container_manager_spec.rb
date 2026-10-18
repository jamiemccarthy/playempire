require "rails_helper"

RSpec.describe ContainerManager, type: :service do
  let(:url) { "http://game-containers.test:8090" }
  let(:manager) { described_class.new(url: url, secret: "shared-secret") }

  def stub_service(method, path)
    WebMock.stub_request(method, "#{url}#{path}").with(headers: { "Authorization" => "Bearer shared-secret" })
  end

  # R-22
  describe "asking the game-containers service" do
    it "creates a game's container with the options' environment, and returns its id" do
      stub = stub_service(:post, "/games/7").with(body: { env: { "EMPIRE_WORLD_X" => "64" } }.to_json)
        .to_return(status: 201, body: { id: "abc123" }.to_json)

      expect(manager.create(game_id: 7, env: { "EMPIRE_WORLD_X" => "64" })).to eq("abc123")
      expect(stub).to have_been_requested
    end

    it "addresses a game by the id in its container name" do
      start = stub_service(:post, "/games/7/start").to_return(status: 204)
      status = stub_service(:get, "/games/7").to_return(status: 200, body: { status: "running" }.to_json)

      manager.start(container_id: "playempire-game-7")
      expect(manager.status_for("playempire-game-7")).to eq("running")
      expect(start).to have_been_requested
      expect(status).to have_been_requested
    end

    it "refuses a name that isn't a game container's, without asking" do
      expect { manager.destroy(container_id: "playempire-docker-socket-proxy") }
        .to raise_error(ContainerManager::Error, /not an app-created game container/)
      expect { manager.read_config("playempire-game-7", "../passwd") }
        .to raise_error(ContainerManager::Error, /Refusing to read config file/)
      expect(WebMock).not_to have_requested(:any, /game-containers/)
    end

    it "raises NotFound for a 404 and Error, with the service's message, for a refusal" do
      stub_service(:post, "/games/7/stop").to_return(status: 404, body: { error: "Container playempire-game-7 not found" }.to_json)
      stub_service(:post, "/games/7/start").to_return(status: 502, body: { error: "Docker refused to start" }.to_json)

      expect { manager.stop(container_id: "playempire-game-7") }.to raise_error(ContainerManager::NotFound, /not found/)
      expect { manager.start(container_id: "playempire-game-7") }.to raise_error(ContainerManager::Error, /502: Docker refused to start/)
    end

    it "reads a config file or newcap_script as text, and nil when absent" do
      stub_service(:get, "/games/7/config/schedule").to_return(status: 200, body: "every 10 minutes\n")
      stub_service(:get, "/games/7/newcap_script").to_return(status: 404, body: { error: "absent" }.to_json)

      expect(manager.read_config("playempire-game-7", "schedule")).to eq("every 10 minutes\n")
      expect(manager.read_newcap_script("playempire-game-7")).to be_nil
    end

    it "reads the newest archive as bytes with its name, and nil when there is none" do
      stub_service(:get, "/games/7/archives/newest")
        .to_return({ status: 200, body: "\x1f\x8b binary".b, headers: { "x-archive-name" => "20261018T145800Z.tar.gz" } },
                   { status: 204 })

      archive = manager.read_newest_archive(container_name: "playempire-game-7")
      expect(archive).to eq(name: "20261018T145800Z.tar.gz", data: "\x1f\x8b binary".b)
      expect(archive[:data].encoding).to eq(Encoding::BINARY)
      expect(manager.read_newest_archive(container_name: "playempire-game-7")).to be_nil
    end

    it "lists archives with their times, and containers with symbol keys" do
      stub_service(:get, "/games/7/archives").to_return(status: 200, body: { names: [ "20261018T145800Z.tar.gz" ] }.to_json)
      stub_service(:get, "/containers")
        .to_return(status: 200, body: { containers: [ { id: "abc", name: "playempire-game-7", labels: { "empire.game_id" => "7" }, status: "running" } ] }.to_json)

      expect(manager.list_archives(container_name: "playempire-game-7"))
        .to eq([ { name: "20261018T145800Z.tar.gz", timestamp: Time.utc(2026, 10, 18, 14, 58), game_id: 7 } ])
      expect(manager.list).to eq([ { id: "abc", name: "playempire-game-7", labels: { "empire.game_id" => "7" }, status: "running" } ])
    end

    it "is unavailable with no service configured, unreachable, or with Docker down, and raises on any other call" do
      expect(described_class.new(url: nil, secret: "s").available?).to be(false)
      expect { described_class.new(url: nil, secret: "s").start(container_id: "playempire-game-7") }
        .to raise_error(ContainerManager::Error, /GAME_CONTAINERS_URL is not set/)

      stub_service(:get, "/docker").to_return({ status: 200, body: { available: false }.to_json }, { status: 200, body: { available: true }.to_json })
      expect(manager.available?).to be(false)
      expect(manager.available?).to be(true)

      WebMock.stub_request(:get, "#{url}/docker").to_raise(Errno::ECONNREFUSED)
      expect(manager.available?).to be(false)
    end

    it "says which part is down: the service, or Docker behind it" do
      expect(described_class.new(url: nil, secret: "s").availability).to eq(:service_unreachable)

      stub_service(:get, "/docker").to_return(
        { status: 200, body: { available: true }.to_json },
        { status: 200, body: { available: false }.to_json },
        { status: 401, body: { error: "unauthorised" }.to_json }
      )
      expect(manager.availability).to eq(:available)
      expect(manager.availability).to eq(:docker_unreachable)
      expect(manager.availability).to eq(:service_unreachable)

      WebMock.stub_request(:get, "#{url}/docker").to_timeout
      expect(manager.availability).to eq(:service_unreachable)
    end

    it "returns empty logs when they can't be read, and passes the window on" do
      stub_service(:get, "/games/7/logs?since=20m").to_return(status: 200, body: "empire-backup ok\n")
      stub_service(:get, "/games/8/logs").to_return(status: 502, body: { error: "no" }.to_json)

      expect(manager.logs(container_name: "playempire-game-7", since: "20m")).to eq("empire-backup ok\n")
      expect(manager.logs(container_name: "playempire-game-8")).to eq("")
    end
  end
end
