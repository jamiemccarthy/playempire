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
    allow(container_manager).to receive(:create_world)
    allow(container_manager).to receive(:create).and_return("container-abc")
    allow(container_manager).to receive(:start)
    allow(container_manager).to receive(:logs).and_return("Listening on 0.0.0.0\n")
    allow(container_manager).to receive(:read_newcap_script).and_return(newcap_script)
  end

  # fairland's script for a three-country world: three player countries with
  # capitals, and the visitor country it always ends with.
  let(:newcap_script) do
    <<~SCRIPT
      add 1 1 1 p
      newcap 1 10,4
      add 2 2 2 p
      newcap 2 -20,8
      add 3 3 3 p
      newcap 3 30,-6
      add 4 visitor visitor v
    SCRIPT
  end

  # R-21
  describe "#call" do
    it "writes the config files to the game's config volume" do
      provisioner.call

      expect(container_manager).to have_received(:write_config).with(
        container_name,
        { "econfig" => a_string_including("WORLD_X 72").and(a_string_including("WORLD_Y 36")),
          "ship_types" => options.ship_types_content,
          "schedule" => kind_of(String) }
      )
    end

    it "builds the world with the options' fairland arguments when the data volume has none" do
      allow(container_manager).to receive(:read_newcap_script).and_return(nil, newcap_script)

      provisioner.call

      expect(container_manager).to have_received(:create_world).with(container_name, %w[3 30 6 2 10 10])
    end

    it "builds the world before it creates the server's container" do
      allow(container_manager).to receive(:read_newcap_script).and_return(nil, newcap_script)
      expect(container_manager).to receive(:create_world).ordered
      expect(container_manager).to receive(:create).ordered.and_return("container-abc")

      provisioner.call
    end

    it "leaves a built world alone: fairland's newcap_script is there" do
      provisioner.call

      expect(container_manager).not_to have_received(:create_world)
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
      allow(container_manager).to receive(:logs).and_return("Update schedule read\n")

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

  # R-76
  describe "storing the capital plan" do
    it "stores each capital from the world's newcap_script before queueing setup" do
      expect { provisioner.call }.to have_enqueued_job(GameSetupJob)

      expect(game.planned_capitals.order(:number).pluck(:number, :x, :y))
        .to eq([ [ 1, 10, 4 ], [ 2, -20, 8 ], [ 3, 30, -6 ] ])
    end

    it "stores the plan once, however many times provisioning runs, reading the script once a run" do
      provisioner.call
      described_class.new(game, options, container_manager: container_manager).call

      expect(game.planned_capitals.count).to eq(3)
      expect(container_manager).to have_received(:read_newcap_script).twice
    end

    it "refuses a world whose capital count isn't the game's country count, and queues no setup" do
      allow(container_manager).to receive(:read_newcap_script).and_return("add 1 1 1 p\nnewcap 1 10,4\n")

      expect {
        expect { provisioner.call }.to raise_error(GameProvisioner::Error, /1 capitals; the game expects 3/)
      }.not_to have_enqueued_job(GameSetupJob)
      expect(game.planned_capitals).to be_empty
    end

    it "refuses a world with no script yet" do
      allow(container_manager).to receive(:read_newcap_script).and_return(nil)

      expect { provisioner.call }.to raise_error(GameProvisioner::Error, /0 capitals/)
    end
  end
end
