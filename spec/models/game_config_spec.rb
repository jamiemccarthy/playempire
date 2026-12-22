require "rails_helper"

# R-162
RSpec.describe GameConfig, type: :model do
  let(:manager) { instance_double(ContainerManager, write_config: nil) }
  let(:game) { FactoryBot.create(:game, container_name: "playempire-game-1") }

  def stored = described_class.find_by(game_id: game.id)&.attributes.to_h.slice(*described_class::FILES).compact

  it "stores what it writes to the config volume, replacing only the files written" do
    described_class.write(game, { "econfig" => "WORLD_X 64\n", "schedule" => "every 10 minutes\n" }, manager: manager)
    described_class.write(game, { "schedule" => "every 2 hours\n" }, manager: manager)

    expect(manager).to have_received(:write_config).with("playempire-game-1", { "schedule" => "every 2 hours\n" })
    expect(stored).to eq("econfig" => "WORLD_X 64\n", "schedule" => "every 2 hours\n")
  end

  it "stores nothing when the volume couldn't be written" do
    allow(manager).to receive(:write_config).and_raise(ContainerManager::Error, "docker is down")

    expect { described_class.write(game, { "schedule" => "x" }, manager: manager) }.to raise_error(ContainerManager::Error)
    expect(stored).to be_empty
  end

  it "writes the stored files back to the volume, and refuses without an econfig" do
    expect { described_class.restore(game, manager: manager) }.to raise_error(ArgumentError, /no econfig/)

    described_class.create!(game: game, econfig: "WORLD_X 64\n", schedule: "every 10 minutes\n")
    described_class.restore(game, manager: manager)

    expect(manager).to have_received(:write_config).once
      .with("playempire-game-1", { "econfig" => "WORLD_X 64\n", "schedule" => "every 10 minutes\n" })
  end

  it "goes when its game is destroyed" do
    described_class.create!(game: game, econfig: "WORLD_X 64\n")

    expect { game.reload.destroy! }.to change(described_class, :count).by(-1)
  end

  describe ".copy_missing" do
    let(:containers) { [ { name: "playempire-game-1" }, { name: "playempire-game-2" } ] }

    it "copies the files the volume has, once, whether or not another game can be read" do
      FactoryBot.create(:game, name: "broken", container_name: "playempire-game-2")
      game
      allow(manager).to receive(:read_config) do |container_name, file|
        raise ContainerManager::Error, "docker is down" if container_name == "playempire-game-2"

        { "econfig" => "WORLD_X 64\n", "schedule" => "every 10 minutes\n" }[file]
      end

      2.times { described_class.copy_missing(containers, manager: manager) }

      expect(stored).to eq("econfig" => "WORLD_X 64\n", "schedule" => "every 10 minutes\n")
      expect(manager).to have_received(:read_config).with("playempire-game-1", anything).exactly(3).times
    end

    it "keeps a schedule stored while it was reading" do
      game
      allow(manager).to receive(:read_config) do |_container_name, file|
        described_class.write(game, { "schedule" => "new\n" }, manager: manager) if file == "schedule"
        "old\n"
      end

      described_class.copy_missing(containers, manager: manager)

      expect(stored).to eq("econfig" => "old\n", "ship_types" => "old\n", "schedule" => "new\n")
    end
  end
end
