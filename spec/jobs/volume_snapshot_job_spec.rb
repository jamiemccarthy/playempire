require "rails_helper"

RSpec.describe VolumeSnapshotJob, type: :job do
  let(:manager) { instance_double(ContainerManager) }

  before do
    allow(ContainerManager).to receive(:new).and_return(manager)
    allow(manager).to receive(:available?).and_return(true)
  end

  def make_game(name:, container_name:, next_update_at:)
    FactoryBot.create(:game,
      name: name,
      status: "running",
      container_name: container_name,
      set_up_at: Time.current,
      next_update_at: next_update_at,
      empire_host: "host",
      empire_port: 6665
    )
  end

  it "does nothing when Docker is unavailable" do
    allow(manager).to receive(:available?).and_return(false)
    expect(manager).not_to receive(:snapshot)

    described_class.perform_now
  end

  it "skips games without a container_name" do
    FactoryBot.create(:game, name: "orphan", status: "running", container_name: nil)
    expect(manager).not_to receive(:snapshot)

    described_class.perform_now
  end

  it "creates a snapshot when no update is imminent" do
    make_game(name: "alpha", container_name: "playempire-game-1",
              next_update_at: 30.minutes.from_now)
    expect(manager).to receive(:snapshot).with(container_name: "playempire-game-1").and_return(true)

    described_class.perform_now
  end

  it "skips when an update is imminent" do
    make_game(name: "beta", container_name: "playempire-game-2",
              next_update_at: 1.minute.from_now)
    expect(manager).not_to receive(:snapshot)

    described_class.perform_now
  end

  it "snapshots when next_update_at is nil" do
    make_game(name: "gamma", container_name: "playempire-game-3",
              next_update_at: nil)
    expect(manager).to receive(:snapshot).with(container_name: "playempire-game-3").and_return(true)

    described_class.perform_now
  end
end
