require "rails_helper"

RSpec.describe ContainerManager, type: :service do
  let(:manager) { described_class.new(image: "empserver:test") }

  describe "#create" do
    it "runs docker create with the right arguments" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "create", "--name", "empire-beta",
              "--label", "empire.game_id=1", "--restart", "unless-stopped",
              "--memory", "512m", "--cpus", "1.0",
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

  describe "#list" do
    it "returns containers with parsed labels and status" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "ps", "-a",
              "--filter", "label=empire.game_id",
              "--format", "{{.ID}}\t{{.Label}}\t{{.Status}}")
        .and_return([ "abc\tempire.game_id=1,other=x\tUp 2 minutes\ndef\tempire.game_id=2\tExited (0) 5 minutes ago\n",
                      double(success?: true) ])

      result = manager.list

      expect(result.length).to eq(2)
      expect(result[0]).to eq(id: "abc", labels: { "empire.game_id" => "1", "other" => "x" }, status: "running")
      expect(result[1]).to eq(id: "def", labels: { "empire.game_id" => "2" }, status: "exited")
    end

    it "returns empty array on failure" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "", double(success?: false) ])

      expect(manager.list).to eq([])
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

  describe "#snapshot" do
    it "creates, starts, and removes a one-shot container" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "create", "--name", "empire-beta-snap-20260913T040000Z",
              "--label", "empire.snapshot=20260913T040000Z",
              "-v", "empire-beta-data:/data:ro",
              "-v", "empire-beta-backup:/backup",
              "empserver:test",
              "sh", "-c", /tar czf.*snapshot-20260913T040000Z/)
        .and_return([ "  abc\n", double(success?: true) ])
      expect(Open3).to receive(:capture2e)
        .with("docker", "start", "--attach", "abc")
        .and_return([ "", double(success?: true) ])
      expect(Open3).to receive(:capture2e)
        .with("docker", "rm", "abc")
        .and_return([ "", double(success?: true) ])

      # Stub Time so the stamp is deterministic
      travel_to = Time.parse("2026-09-13 04:00:00 UTC")
      allow(Time).to receive(:now).and_return(travel_to)

      expect(manager.snapshot(container_name: "empire-beta")).to be true
    end

    it "returns false when container creation fails" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "Error\n", double(success?: false) ])

      allow(Time).to receive(:now).and_return(Time.parse("2026-09-13 04:00:00 UTC"))

      expect(manager.snapshot(container_name: "empire-beta")).to be false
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
