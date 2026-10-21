require "rails_helper"

# R-32
RSpec.describe GameContainerStopJob, type: :job do
  let(:manager) { instance_double(ContainerManager) }
  let(:game) do
    FactoryBot.create(:game, status: "finished", finished_at: Time.current, container_name: "playempire-game-7")
  end

  before do
    allow(ContainerManager).to receive(:new).and_return(manager)
  end

  it "stops the finished game's container" do
    allow(manager).to receive(:stop)

    described_class.perform_now(game)

    expect(manager).to have_received(:stop).with(container_id: "playempire-game-7")
  end

  it "leaves the container alone when the game isn't finished" do
    game.update!(status: "running", finished_at: nil)
    allow(manager).to receive(:stop)

    described_class.perform_now(game)

    expect(manager).not_to have_received(:stop)
  end

  it "is done when the container is already gone" do
    allow(manager).to receive(:stop).and_raise(ContainerManager::NotFound, "gone")

    expect {
      described_class.perform_now(game)
    }.not_to have_enqueued_job(described_class)
  end

  it "is retried when Docker refuses" do
    allow(manager).to receive(:stop).and_raise(ContainerManager::Error, "refused")

    expect {
      described_class.perform_now(game)
    }.to have_enqueued_job(described_class).with(game)
  end
end
