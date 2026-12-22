require "rails_helper"

RSpec.describe GameReconciliationJob, type: :job do
  let(:container_manager) { instance_double(ContainerManager, available?: true, read_config: nil) }

  before { allow(ContainerManager).to receive(:new).and_return(container_manager) }

  # R-124
  it "records new container restarts from the one listing it reconciles" do
    game = FactoryBot.create(:game, container_name: "empire-game-1")
    allow(container_manager).to receive(:list)
      .and_return([ { id: "c1", name: "empire-game-1", labels: { "empire.game_id" => game.id.to_s },
                      status: "running", restart_count: 3 } ])

    described_class.perform_now

    expect(game.container_restarts.pluck(:restarts)).to eq([ 3 ])
    expect(container_manager).to have_received(:list).once
  end

  # R-161
  it "records the image each game's container was created from, and keeps it when Docker doesn't say" do
    game = FactoryBot.create(:game, container_name: "empire-game-1")
    container = { id: "c1", name: "empire-game-1", labels: { "empire.game_id" => game.id.to_s }, status: "running" }

    [ [ { image: "empserver:sha-a" }, "empserver:sha-a" ], [ {}, "empserver:sha-a" ],
      [ { image: "empserver:sha-b" }, "empserver:sha-b" ] ].each do |details, recorded|
      allow(container_manager).to receive(:list).and_return([ container.merge(details) ])
      described_class.perform_now
      expect(game.reload.server_image).to eq(recorded)
    end
  end

  # R-162
  it "copies the config files of a game with none stored" do
    game = FactoryBot.create(:game, container_name: "empire-game-1")
    allow(container_manager).to receive(:list)
      .and_return([ { id: "c1", name: "empire-game-1", labels: { "empire.game_id" => game.id.to_s }, status: "running" } ])
    allow(container_manager).to receive(:read_config).with("empire-game-1", "econfig").and_return("WORLD_X 64\n")

    described_class.perform_now

    expect(game.game_config.econfig).to eq("WORLD_X 64\n")
  end
end
