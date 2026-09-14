require "rails_helper"

RSpec.describe BackupUploadJob, type: :job do
  let(:manager) { instance_double(ContainerManager) }
  let(:uploader) { instance_double(R2BackupUploader) }

  before do
    allow(ContainerManager).to receive(:new).and_return(manager)
    allow(R2BackupUploader).to receive(:new).and_return(uploader)
  end

  it "does nothing when Docker is unavailable" do
    allow(manager).to receive(:available?).and_return(false)
    expect(uploader).not_to receive(:call)

    described_class.perform_now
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

  it "skips games without a container_name" do
    allow(manager).to receive(:available?).and_return(true)
    allow(uploader).to receive(:call)

    FactoryBot.create(:game, name: "orphan", status: "running", container_name: nil)

    described_class.perform_now

    expect(uploader).not_to have_received(:call)
  end
end
