require "rails_helper"

RSpec.describe BackupUploadJob, type: :job do
  let(:manager) { instance_double(ContainerManager) }
  let(:uploader) { instance_double(R2BackupUploader) }

  before do
    allow(ContainerManager).to receive(:new).and_return(manager)
    allow(R2BackupUploader).to receive(:new).and_return(uploader)
  end

  it "says so, and uploads nothing, when Docker is unavailable" do
    allow(manager).to receive(:available?).and_return(false)
    allow(Rails.logger).to receive(:warn)
    expect(uploader).not_to receive(:call)

    described_class.perform_now

    expect(Rails.logger).to have_received(:warn).with(/\[r2-backup\] Docker is unreachable/)
  end

  it "says so when a running game has no container to read" do
    allow(manager).to receive(:available?).and_return(true)
    allow(Rails.logger).to receive(:warn)
    FactoryBot.create(:game, name: "orphan", status: "running", container_name: nil, empire_host: nil)
    expect(uploader).not_to receive(:call)

    described_class.perform_now

    expect(Rails.logger).to have_received(:warn).with("[r2-backup] orphan: no container to read archives from")
  end

  it "uploads for each running game with a container_name" do
    allow(manager).to receive(:available?).and_return(true)
    allow(uploader).to receive(:call).and_return(true)

    FactoryBot.create(:game, name: "alpha", status: "running",
      container_name: "playempire-game-1", set_up_at: Time.current,
      empire_host: "h", empire_port: 6665)

    described_class.perform_now

    expect(uploader).to have_received(:call).once
  end

  it "uploads for a game on a Kamal accessory, which has an empire_host but no container_name" do
    allow(manager).to receive(:available?).and_return(true)
    allow(uploader).to receive(:call).and_return(true)

    game = FactoryBot.create(:game, name: "alpha", status: "running", container_name: nil,
      empire_host: "playempire-empire-alpha", set_up_at: Time.current)

    described_class.perform_now

    expect(R2BackupUploader).to have_received(:new).with(game, manager: manager)
    expect(uploader).to have_received(:call).once
  end

  it "skips games with neither a container_name nor an empire_host" do
    allow(manager).to receive(:available?).and_return(true)
    allow(uploader).to receive(:call)

    FactoryBot.create(:game, name: "orphan", status: "running", container_name: nil, empire_host: nil)

    described_class.perform_now

    expect(uploader).not_to have_received(:call)
  end
end
