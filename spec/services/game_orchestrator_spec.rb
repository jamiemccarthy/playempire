require "rails_helper"

RSpec.describe GameOrchestrator, type: :service do
  let(:options) { GameOptions.new(name: "beta", num_countries: 3) }
  let(:container_manager) { instance_double(ContainerManager) }

  subject(:orchestrator) { described_class.new(options, container_manager: container_manager) }

  before do
    allow(container_manager).to receive(:create).and_return("container-abc")
    allow(container_manager).to receive(:start)
    allow(GameSetupJob).to receive(:perform_later)
    allow(Open3).to receive(:capture2e)
      .with("docker", "logs", "empire-beta", "2>&1")
      .and_return([ "Empire server ready\n", double(success?: true) ])
  end

  describe "#call" do
    it "creates a Game row from the options" do
      orchestrator.call

      game = Game.find_by(name: "beta")
      expect(game).to be_present
      expect(game.status).to eq("pending")
      expect(game.world_x).to eq(64)
      expect(game.blitz).to be(false)
    end

    it "creates and starts a container" do
      expect(container_manager).to receive(:create).with(
        game_id: kind_of(Integer),
        name: "empire-beta",
        env: kind_of(Hash),
        config_dir: kind_of(String)
      ).and_return("container-abc")
      expect(container_manager).to receive(:start).with(container_id: "container-abc")

      orchestrator.call
    end

    it "stores the container name and host on the game" do
      orchestrator.call

      game = Game.find_by(name: "beta")
      expect(game.container_name).to eq("empire-beta")
      expect(game.empire_host).to eq("empire-beta")
      expect(game.empire_port).to eq(6665)
    end

    it "renders config files to tmp" do
      orchestrator.call

      dir = Rails.root.join("tmp/empire-configs/beta")
      expect(File.exist?(dir.join("econfig"))).to be(true)
      expect(File.exist?(dir.join("schedule"))).to be(true)
      expect(File.exist?(dir.join("pre_update_hook"))).to be(true)

      econfig = File.read(dir.join("econfig"))
      expect(econfig).to include("WORLD_X 64")
      expect(econfig).to include("WORLD_Y 32")
    end

    it "enqueues GameSetupJob" do
      expect(GameSetupJob).to receive(:perform_later).with(kind_of(Game))

      orchestrator.call
    end

    it "waits for the container to be ready" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "logs", "empire-beta", "2>&1")
        .and_return(
          [ "Empire server ready\n", double(success?: true) ]
        )

      orchestrator.call
    end

    it "raises if the game already exists" do
      FactoryBot.create(:game, name: "beta")

      expect { orchestrator.call }.to raise_error(GameOrchestrator::Error, /already exists/)
    end

    it "logs its progress" do
      orchestrator.call

      expect(orchestrator.log).to include(match(/created Game row/))
      expect(orchestrator.log).to include(match(/created container/))
      expect(orchestrator.log).to include(match(/started container/))
      expect(orchestrator.log).to include(match(/accepting connections/))
      expect(orchestrator.log).to include(match(/enqueued GameSetupJob/))
    end
  end

  describe "cleanup" do
    after do
      FileUtils.rm_rf(Rails.root.join("tmp/empire-configs/beta"))
    end
  end
end
