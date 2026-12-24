require "json"
require "rack"
require "rack/mock"
require_relative "../../game_containers/lib/game_containers"

RSpec.describe GameContainers::Server do
  let(:secret) { "shared-secret" }
  let(:docker) { instance_double(GameContainers::Docker) }
  let(:app) { described_class.new(docker: docker, secret: secret) }
  let(:client) { Rack::MockRequest.new(app) }
  let(:auth) { { "HTTP_AUTHORIZATION" => "Bearer #{secret}" } }

  def send_json(method, path, payload, headers = auth)
    client.request(method, path, headers.merge(input: JSON.generate(payload), "CONTENT_TYPE" => "application/json"))
  end

  def parsed(response) = JSON.parse(response.body)

  # R-89
  describe "what a caller can make it do" do
    it "answers its health check without the secret, and nothing else" do
      expect(client.get("/up").status).to eq(200)
      expect(client.get("/docker").status).to eq(401)
      expect(client.get("/games/7", "HTTP_AUTHORIZATION" => "Bearer wrong").status).to eq(401)
      expect(client.post("/games/7/start").status).to eq(401)
    end

    it "manages a game named by its id, through Docker's fixed operations" do
      allow(docker).to receive(:status_for).with("playempire-game-7").and_return("running")
      allow(docker).to receive(:start)
      allow(docker).to receive(:stop)
      allow(docker).to receive(:destroy)
      allow(docker).to receive(:remove_volumes)

      expect(parsed(client.get("/games/7", auth))).to eq("status" => "running")
      expect(client.post("/games/7/start", auth).status).to eq(204)
      expect(client.post("/games/7/stop", auth).status).to eq(204)
      expect(client.delete("/games/7", auth).status).to eq(204)
      expect(client.delete("/games/7/volumes", auth).status).to eq(204)

      expect(docker).to have_received(:start).with(container_id: "playempire-game-7")
      expect(docker).to have_received(:stop).with(container_id: "playempire-game-7")
      expect(docker).to have_received(:destroy).with(container_id: "playempire-game-7")
      expect(docker).to have_received(:remove_volumes).with("playempire-game-7")
    end

    it "has no route for anything but a game id, so it can't reach another container" do
      [ "/games/abc", "/games/playempire-game-7", "/games/7/../../containers/x", "/containers/abc", "/images", "/exec" ].each do |path|
        expect(client.get(path, auth).status).to eq(404), "answered #{path}"
        expect(client.post(path, auth).status).to eq(404), "answered POST #{path}"
      end
    end

    it "creates a container with only EMPIRE_* variables, each a short line of printable text" do
      allow(docker).to receive(:create).and_return("abc123")

      response = send_json("POST", "/games/7", { env: { "EMPIRE_WORLD_X" => "64", "EMPIRE_PRIVLOG" => "deity@mail.playempire.net" } })
      expect(response.status).to eq(201)
      expect(parsed(response)).to eq("id" => "abc123")
      expect(docker).to have_received(:create)
        .with(game_id: 7, env: { "EMPIRE_WORLD_X" => "64", "EMPIRE_PRIVLOG" => "deity@mail.playempire.net" })

      [ { "LD_PRELOAD" => "/x.so" }, { "PATH" => "/tmp" }, { "EMPIRE_X" => "two\nlines" }, { "EMPIRE_X" => 64 }, "EMPIRE_X=1" ].each do |env|
        expect(send_json("POST", "/games/8", { env: env }).status).to eq(422), "accepted #{env.inspect}"
      end
      expect(docker).to have_received(:create).once
    end

    it "writes only a few named text files, and marks executable only files among them" do
      allow(docker).to receive(:write_config)

      ok = send_json("PUT", "/games/7/config", { files: { "schedule" => "every 10 minutes\n" } })
      expect(ok.status).to eq(204)
      expect(docker).to have_received(:write_config).with("playempire-game-7", { "schedule" => "every 10 minutes\n" }, executable: [])

      [
        { files: { "../econfig" => "x" } },
        { files: { "Econfig" => "x" } },
        { files: {} },
        { files: { "schedule" => "x" * 70_000 } },
        { files: { "schedule" => 1 } },
        { files: { "schedule" => "x" }, executable: [ "econfig" ] },
        { files: (1..6).to_h { |n| [ "file_#{'a' * n}", "x" ] } }
      ].each do |payload|
        expect(send_json("PUT", "/games/7/config", payload).status).to eq(422), "accepted #{payload.inspect[0, 80]}"
      end
      expect(docker).to have_received(:write_config).once
    end

    it "reads only a named config file, and says when it is absent" do
      allow(docker).to receive(:read_config).with("playempire-game-7", "schedule").and_return("every 10 minutes\n")
      allow(docker).to receive(:read_config).with("playempire-game-7", "econfig").and_return(nil)

      expect(client.get("/games/7/config/schedule", auth).body).to eq("every 10 minutes\n")
      expect(client.get("/games/7/config/econfig", auth).status).to eq(404)
      expect(client.get("/games/7/config/..%2Fpasswd", auth).status).to eq(422)
      expect(client.get("/games/7/config/sub/file", auth).status).to eq(422)
    end

    it "builds a world only from six whole numbers" do
      allow(docker).to receive(:create_world)

      expect(send_json("POST", "/games/7/world", { fairland_args: %w[3 30 6 2 10 10] }).status).to eq(204)
      expect(docker).to have_received(:create_world).with("playempire-game-7", %w[3 30 6 2 10 10])

      [ %w[3 30 6 2], [ "3", "30", "6", "2", "10", "2; rm -rf /" ], [ 3, 30, 6, 2, 10, 10 ], %w[3 30 6 2 10 99999] ].each do |args|
        expect(send_json("POST", "/games/7/world", { fairland_args: args }).status).to eq(422), "accepted #{args.inspect}"
      end
    end

    it "refuses a body over its limit, or one that isn't a JSON object" do
      allow(docker).to receive(:create)

      big = client.post("/games/7", auth.merge(input: "{\"env\":{}," + (" " * 1_048_600) + "}"))
      expect(big.status).to eq(422)
      expect(client.post("/games/7", auth.merge(input: "[]")).status).to eq(422)
      expect(client.post("/games/7", auth.merge(input: "not json")).status).to eq(400)
      expect(docker).not_to have_received(:create)
    end

    it "passes on only a log window that looks like a time" do
      allow(docker).to receive(:logs).and_return("Listening on 0.0.0.0\n")

      expect(client.get("/games/7/logs?since=2026-10-18T14:00:00", auth).body).to eq("Listening on 0.0.0.0\n")
      expect(docker).to have_received(:logs).with(container_name: "playempire-game-7", since: "2026-10-18T14:00:00")
      expect(client.get("/games/7/logs?since=1h%20--details", auth).status).to eq(422)
    end

    it "returns the container list Docker gives, which carries no environment" do
      allow(docker).to receive(:list).and_return([ { id: "abc", name: "playempire-game-7", labels: { "empire.game_id" => "7" }, status: "running" } ])

      containers = parsed(client.get("/containers", auth))["containers"]
      expect(containers.first.keys).to contain_exactly("id", "name", "labels", "status")
    end
  end

  # R-22
  describe "Docker's answers" do
    it "reports a missing container as 404 and Docker's refusal as 502, with Docker's message" do
      allow(docker).to receive(:stop).and_raise(GameContainers::Docker::NotFound, "Container playempire-game-7 not found")
      allow(docker).to receive(:start).and_raise(GameContainers::Docker::Error, "Docker refused to start")

      expect(client.post("/games/7/stop", auth).status).to eq(404)
      response = client.post("/games/7/start", auth)
      expect(response.status).to eq(502)
      expect(parsed(response)).to eq("error" => "Docker refused to start")
    end

    it "streams the newest archive with its name, or 204 when there is none" do
      allow(docker).to receive(:read_newest_archive)
        .and_return({ name: "20261018T145800Z.tar.gz", data: "\x1f\x8b binary".b }, nil)

      response = client.get("/games/7/archives/newest", auth)
      expect(response.status).to eq(200)
      expect(response.headers["x-archive-name"]).to eq("20261018T145800Z.tar.gz")
      expect(response.body.b).to eq("\x1f\x8b binary".b)
      expect(client.get("/games/7/archives/newest", auth).status).to eq(204)
    end

    it "says whether Docker is reachable" do
      allow(docker).to receive(:available?).and_return(true)

      expect(parsed(client.get("/docker", auth))).to eq("available" => true)
    end
  end
end
