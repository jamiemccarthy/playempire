require "rails_helper"

# R-56
RSpec.describe GameContainerRemovalJob, type: :job do
  let(:manager) { instance_double(ContainerManager) }

  before do
    allow(ContainerManager).to receive(:new).and_return(manager)
  end

  it "removes the container, then its volumes" do
    calls = []
    allow(manager).to receive(:destroy) { |**kwargs| calls << [ :destroy, kwargs[:container_id] ] }
    allow(manager).to receive(:remove_volumes) { |name| calls << [ :remove_volumes, name ] }

    described_class.perform_now("playempire-game-7")

    expect(calls).to eq([ [ :destroy, "playempire-game-7" ], [ :remove_volumes, "playempire-game-7" ] ])
  end

  it "still removes the volumes when the container is already gone" do
    allow(manager).to receive(:destroy).and_raise(ContainerManager::NotFound, "gone")
    allow(manager).to receive(:remove_volumes)

    described_class.perform_now("playempire-game-7")

    expect(manager).to have_received(:remove_volumes).with("playempire-game-7")
  end

  it "is retried when Docker refuses" do
    allow(manager).to receive(:destroy).and_raise(ContainerManager::Error, "refused")

    expect {
      described_class.perform_now("playempire-game-7")
    }.to have_enqueued_job(described_class).with("playempire-game-7")
  end
end
