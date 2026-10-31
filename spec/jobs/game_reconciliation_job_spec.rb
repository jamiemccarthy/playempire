require "rails_helper"

RSpec.describe GameReconciliationJob, type: :job do
  let(:container_manager) { instance_double(ContainerManager, available?: true) }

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
end
