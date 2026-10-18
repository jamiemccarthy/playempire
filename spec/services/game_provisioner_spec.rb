require "rails_helper"

RSpec.describe GameProvisioner, type: :service do
  let(:options) { GameOptions.new(name: "beta", num_countries: 3) }
  let(:game) { Game.create!(options.game_attributes) }
  let(:container_manager) { instance_double(ContainerManager) }
  let(:container_name) { "playempire-game-#{game.id}" }

  subject(:provisioner) { described_class.new(game, options, container_manager: container_manager) }

  before do
    allow(container_manager).to receive(:status_for).and_return(nil)
    allow(container_manager).to receive(:write_config)
    allow(container_manager).to receive(:create).and_return("container-abc")
    allow(container_manager).to receive(:start)
    allow(container_manager).to receive(:logs).and_return("Listening on 0.0.0.0\n")
  end

  # R-21
  describe "#call" do
    it "writes the three config files to the game's config volume" do
      provisioner.call

      expect(container_manager).to have_received(:write_config).with(
        container_name,
        hash_including("econfig" => a_string_including("WORLD_X 64").and(a_string_including("WORLD_Y 32")),
                       "schedule" => kind_of(String), "pre_update_hook" => kind_of(String)),
        executable: %w[pre_update_hook]
      )
    end

    it "creates and starts the container, and records it on the game" do
      provisioner.call

      expect(container_manager).to have_received(:create).with(game_id: game.id, env: options.container_env)
      expect(container_manager).to have_received(:start).with(container_id: container_name)
      host, port = ContainerManager.endpoint_for(game.id)
      expect(game.reload).to have_attributes(container_name: container_name, empire_host: host, empire_port: port)
    end

    it "queues GameSetupJob once the container is accepting connections" do
      expect { provisioner.call }.to have_enqueued_job(GameSetupJob).with(game)
    end

    it "raises NotReady, and queues no setup, while the container is still booting" do
      allow(container_manager).to receive(:logs).and_return("entrypoint: no world in /usr/local/var/empire, creating one\n")

      expect {
        expect { provisioner.call }.to raise_error(GameProvisioner::NotReady)
      }.not_to have_enqueued_job(GameSetupJob)
    end

    it "doesn't create a second container when one with the game's name exists" do
      allow(container_manager).to receive(:status_for).with(container_name).and_return("running")

      provisioner.call

      expect(container_manager).not_to have_received(:create)
      expect(container_manager).to have_received(:start).with(container_id: container_name)
      expect(game.reload.container_name).to eq(container_name)
    end
  end
end
