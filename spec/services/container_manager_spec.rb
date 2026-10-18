require "rails_helper"

# R-22
RSpec.describe ContainerManager, type: :service do
  let(:manager) { described_class.new(image: "empserver:test") }

  describe "#create" do
    it "runs docker create with the right arguments" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "create", "--name", "empire-beta",
              "--label", "empire.game_id=1", "--restart", "unless-stopped",
              "--memory", "64m", "--cpus", "1.0",
              "-v", "/tmp/config:/usr/local/etc/empire:ro",
              "-v", "empire-beta-data:/usr/local/var/empire",
              "-v", "empire-beta-backup:/backup",
              "-e", "EMPIRE_WORLD_X=64",
              "empserver:test")
        .and_return([ "  abc123\n", double(success?: true) ])

      id = manager.create(
        game_id: 1, name: "empire-beta",
        env: { "EMPIRE_WORLD_X" => "64" },
        config_dir: "/tmp/config"
      )

      expect(id).to eq("abc123")
    end

    it "raises on failure" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "Error: conflict\n", double(success?: false) ])

      expect {
        manager.create(game_id: 1, name: "dup", env: {}, config_dir: "/tmp")
      }.to raise_error(ContainerManager::Error)
    end
  end

  describe "#start" do
    it "runs docker start" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "start", "abc123")
        .and_return([ "abc123\n", double(success?: true) ])

      manager.start(container_id: "abc123")
    end
  end

  describe "#stop" do
    it "runs docker stop" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "stop", "-t", "30", "abc123")
        .and_return([ "abc123\n", double(success?: true) ])

      manager.stop(container_id: "abc123")
    end

    it "raises NotFound for a missing container" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "Error: No such container: abc\n", double(success?: false) ])

      expect { manager.stop(container_id: "abc") }.to raise_error(ContainerManager::NotFound)
    end
  end

  describe "#destroy" do
    it "runs docker rm -f -v" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "rm", "-f", "-v", "abc123")
        .and_return([ "abc123\n", double(success?: true) ])

      manager.destroy(container_id: "abc123")
    end
  end

  describe "#available?" do
    def spawning(*command)
      allow(Process).to receive(:spawn).with("docker", "info", out: File::NULL, err: File::NULL)
        .and_wrap_original { |original, *, **options| original.call(*command, **options) }
    end

    it "is true when docker info succeeds" do
      spawning("true")
      expect(manager.available?).to be true
    end

    it "is false when docker info fails" do
      spawning("false")
      expect(manager.available?).to be false
    end

    it "gives up on a docker info that doesn't answer in time" do
      stub_const("ContainerManager::AVAILABILITY_TIMEOUT", 0.2)
      spawning("sleep", "5")

      started = Time.now
      expect(manager.available?).to be false
      expect(Time.now - started).to be < 2
    end
  end

  describe "#remove_volumes" do
    it "removes the container's named data and backup volumes" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "volume", "rm", "--force", "playempire-game-3-data", "playempire-game-3-backup")
        .and_return([ "", double(success?: true) ])

      manager.remove_volumes("playempire-game-3")
    end

    it "raises with Docker's message when it refuses" do
      allow(Open3).to receive(:capture2e).and_return([ "volume is in use", double(success?: false) ])

      expect { manager.remove_volumes("playempire-game-3") }.to raise_error(ContainerManager::Error, /volume is in use/)
    end

    it "refuses any name that isn't an app-created game container's, without calling Docker" do
      allow(Open3).to receive(:capture2e)

      [ "playempire-empire-alpha", "playempire-game-", "playempire-game-3-data", "other-game-3", "", nil ].each do |name|
        expect { manager.remove_volumes(name) }
          .to raise_error(ContainerManager::Error, /not an app-created game container/), "accepted #{name.inspect}"
      end
      expect(Open3).not_to have_received(:capture2e)
    end
  end

  describe "#read_newest_archive" do
    def docker_ok(output) = [ output, double(success?: true) ]
    def docker_failed(output) = [ output, double(success?: false) ]

    before do
      allow(Open3).to receive(:capture2e).with("docker", "create", any_args).and_return(docker_ok("tmp1\n"))
      allow(Open3).to receive(:capture2e).with("docker", "rm", "tmp1").and_return(docker_ok("tmp1\n"))
    end

    it "returns the newest archive's name and contents" do
      allow(Open3).to receive(:capture3).with("docker", "start", "--attach", "tmp1", binmode: true)
        .and_return([ "20260913T142300Z.tar.gz\ngzip-bytes", "", double(success?: true) ])

      expect(manager.read_newest_archive(container_name: "playempire-game-3"))
        .to eq(name: "20260913T142300Z.tar.gz", data: "gzip-bytes")
      expect(Open3).to have_received(:capture2e).with("docker", "rm", "tmp1")
    end

    it "is nil when the volume holds no archives" do
      allow(Open3).to receive(:capture3).with("docker", "start", "--attach", "tmp1", binmode: true)
        .and_return([ "", "", double(success?: true) ])

      expect(manager.read_newest_archive(container_name: "playempire-game-3")).to be_nil
    end

    it "raises with Docker's message when the reader can't be created" do
      allow(Open3).to receive(:capture2e).with("docker", "create", any_args)
        .and_return(docker_failed("Error response from daemon: denied"))

      expect { manager.read_newest_archive(container_name: "playempire-game-3") }
        .to raise_error(ContainerManager::Error, /playempire-game-3: Error response from daemon: denied/)
    end

    it "raises with Docker's error output but never the archive's bytes when reading fails" do
      allow(Open3).to receive(:capture3).with("docker", "start", "--attach", "tmp1", binmode: true)
        .and_return([ "an archive name with spaces.tar.gz\nsecret-bytes", "cat: read error", double(success?: false) ])

      expect { manager.read_newest_archive(container_name: "playempire-game-3") }
        .to raise_error(ContainerManager::Error) { |error|
          expect(error.message).to include("cat: read error")
          expect(error.message).not_to include("secret-bytes")
        }
      expect(Open3).to have_received(:capture2e).with("docker", "rm", "tmp1")
    end
  end

  describe "#list" do
    it "returns containers with id, name, the game label, and status" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "ps", "-a",
              "--filter", "label=empire.game_id",
              "--format", "{{.ID}}\t{{.Names}}\t{{.Label \"empire.game_id\"}}\t{{.Status}}")
        .and_return([ "abc\tplayempire-game-1\t1\tUp 2 minutes\n" \
                      "def\tplayempire-game-2\t2\tExited (0) 5 minutes ago\n",
                      double(success?: true) ])

      result = manager.list

      expect(result.length).to eq(2)
      expect(result[0]).to eq(
        id: "abc", name: "playempire-game-1",
        labels: { "empire.game_id" => "1" }, status: "running"
      )
      expect(result[1]).to eq(
        id: "def", name: "playempire-game-2",
        labels: { "empire.game_id" => "2" }, status: "exited"
      )
    end

    it "sets empty labels for a container that predates the label" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "abc\tplayempire-game-9\t\tUp 2 minutes\n",
                      double(success?: true) ])

      result = manager.list

      expect(result[0]).to eq(
        id: "abc", name: "playempire-game-9", labels: {}, status: "running"
      )
    end

    it "returns empty array on failure" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "", double(success?: false) ])

      expect(manager.list).to eq([])
    end
  end

  describe "#status_for" do
    it "returns Docker's status for a named container" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "inspect", "--format", "{{.State.Status}}", "playempire-game-3")
        .and_return([ "running\n", double(success?: true) ])

      expect(manager.status_for("playempire-game-3")).to eq("running")
    end

    it "returns nil for a container Docker does not have" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "Error: No such object\n", double(success?: false) ])

      expect(manager.status_for("playempire-game-999")).to be_nil
    end
  end

  describe "#list_archives" do
    it "lists archives sorted newest-first with parsed timestamps" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "exec", "empire-alpha",
              "sh", "-c", "ls -t /backup/*.tar.gz 2>/dev/null")
        .and_return([ "/backup/20260913T142300Z.tar.gz\n/backup/20260913T132300Z.tar.gz\n",
                      double(success?: true) ])

      archives = manager.list_archives(container_name: "empire-alpha")

      expect(archives.length).to eq(2)
      expect(archives[0][:name]).to eq("20260913T142300Z.tar.gz")
      expect(archives[0][:timestamp]).to eq(Time.parse("20260913T142300Z"))
      expect(archives[1][:name]).to eq("20260913T132300Z.tar.gz")
    end

    it "returns empty array when container is not running" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "", double(success?: false) ])

      expect(manager.list_archives(container_name: "stopped")).to eq([])
    end

    it "returns empty array when there are no archives" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "", double(success?: true) ])

      expect(manager.list_archives(container_name: "empty")).to eq([])
    end
  end

  describe "container naming" do
    it "uses the game id" do
      expect(ContainerManager.container_name(42)).to eq("playempire-game-42")
    end
  end

  describe "default image" do
    it "uses the dev image in development" do
      allow(Rails.env).to receive(:production?).and_return(false)
      manager = described_class.new
      expect(Open3).to receive(:capture2e)
        .with("docker", *any_args) do |_, *args|
          expect(args).to include("empserver:4.4.1")
          [ "  id\n", double(success?: true) ]
        end
      manager.create(game_id: 1, name: "x", env: {}, config_dir: "/tmp")
    end

    it "uses the production image in production" do
      allow(Rails.env).to receive(:production?).and_return(true)
      manager = described_class.new
      expect(Open3).to receive(:capture2e) do |_, *args|
        expect(args).to include(ContainerManager::PRODUCTION_IMAGE)
        [ "  id\n", double(success?: true) ]
      end
      manager.create(game_id: 1, name: "x", env: {}, config_dir: "/tmp")
    end
  end
end
