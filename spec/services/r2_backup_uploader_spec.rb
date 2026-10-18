require "rails_helper"

# R-53
RSpec.describe R2BackupUploader, type: :service do
  let(:manager) { instance_double(ContainerManager) }
  let(:s3_client) { instance_double(Aws::S3::Client) }
  let(:game) do
    FactoryBot.create(:game,
      name: "alpha",
      status: "running",
      container_name: "playempire-game-3",
      set_up_at: Time.current,
      empire_host: "host",
      empire_port: 6665
    )
  end
  let(:uploader) { described_class.new(game, manager: manager) }

  before do
    allow(Aws::S3::Client).to receive(:new).and_return(s3_client)
    allow(ENV).to receive(:fetch).with("EMPIRE_BACKUP_KEEP", 288).and_return(288)
    allow(ENV).to receive(:[]).with("AWS_ACCESS_KEY_ID").and_return("key")
    allow(ENV).to receive(:[]).with("AWS_SECRET_ACCESS_KEY").and_return("secret")
    allow(ENV).to receive(:[]).with("CLOUDFLARE_ACCOUNT_ID").and_return("acct")
    allow(ENV).to receive(:[]).with("AWS_BUCKET").and_return("bucket")
  end

  describe "#call" do
    it "uploads the newest archive to R2 when it is not already there" do
      allow(manager).to receive(:read_newest_archive)
        .with(container_name: "playempire-game-3")
        .and_return({ name: "20260913T142300Z.tar.gz", data: "gzip-data" })
      allow(s3_client).to receive(:head_object)
        .with(bucket: "bucket", key: "backups/#{game.id}/20260913T142300Z.tar.gz")
        .and_raise(Aws::S3::Errors::NotFound.new(nil, "not found"))
      allow(s3_client).to receive(:put_object).and_return(nil)
      allow(s3_client).to receive(:list_objects_v2).and_return(
        double(contents: [])
      )

      expect(uploader.call).to be true
      expect(game.reload.backup_uploaded_at).to be_within(1.second).of(Time.current)
      expect(s3_client).to have_received(:put_object).with(
        bucket: "bucket",
        key: "backups/#{game.id}/20260913T142300Z.tar.gz",
        body: "gzip-data",
        content_type: "application/gzip",
        metadata: { "game" => "alpha" }
      )
    end

    it "skips upload when the archive is already in R2" do
      allow(manager).to receive(:read_newest_archive)
        .with(container_name: "playempire-game-3")
        .and_return({ name: "20260913T142300Z.tar.gz", data: "gzip-data" })
      allow(s3_client).to receive(:head_object).and_return(double(etag: "abc"))

      expect(uploader.call).to be false
      expect(game.reload.backup_uploaded_at).to be_nil
      expect(s3_client).not_to receive(:put_object)
    end

    it "says so, and returns false, when there are no archives" do
      allow(manager).to receive(:read_newest_archive)
        .with(container_name: "playempire-game-3")
        .and_return(nil)
      allow(Rails.logger).to receive(:warn)

      expect(uploader.call).to be false
      expect(Rails.logger).to have_received(:warn).with("[r2-backup] alpha: no archives in playempire-game-3-backup")
    end

    it "logs Docker's reason, and returns false, when the archives can't be read" do
      allow(manager).to receive(:read_newest_archive)
        .and_raise(ContainerManager::Error, "Docker refused to create a reader for playempire-game-3: denied")
      allow(Rails.logger).to receive(:error)

      expect(uploader.call).to be false
      expect(Rails.logger).to have_received(:error)
        .with("[r2-backup] alpha: Docker refused to create a reader for playempire-game-3: denied")
    end

    it "returns false when the game has no container to read" do
      game.update!(container_name: nil, empire_host: nil)

      expect(uploader.call).to be false
    end

    it "reads an accessory game's archives through the container named by empire_host" do
      game.update!(container_name: nil, empire_host: "playempire-empire-alpha")
      allow(manager).to receive(:read_newest_archive)
        .with(container_name: "playempire-empire-alpha").and_return(nil)

      uploader.call

      expect(manager).to have_received(:read_newest_archive).with(container_name: "playempire-empire-alpha")
    end

    it "prunes old archives past the keep count" do
      allow(ENV).to receive(:fetch).with("EMPIRE_BACKUP_KEEP", 288).and_return(2)
      allow(manager).to receive(:read_newest_archive)
        .with(container_name: "playempire-game-3")
        .and_return({ name: "20260913T142300Z.tar.gz", data: "gzip-data" })
      allow(s3_client).to receive(:head_object)
        .and_raise(Aws::S3::Errors::NotFound.new(nil, "not found"))
      allow(s3_client).to receive(:put_object).and_return(nil)
      allow(s3_client).to receive(:delete_objects).and_return(nil)

      old_objects = Array.new(3) do |i|
        double(key: "backups/#{game.id}/old-#{i}.tar.gz", last_modified: Time.current - i.days)
      end
      new_object = double(key: "backups/#{game.id}/20260913T142300Z.tar.gz", last_modified: Time.current)
      allow(s3_client).to receive(:list_objects_v2)
        .with(bucket: "bucket", prefix: "backups/#{game.id}/")
        .and_return(double(contents: old_objects + [ new_object ]))

      uploader.call

      expect(s3_client).to have_received(:delete_objects).with(
        bucket: "bucket",
        delete: { objects: [
          { key: "backups/#{game.id}/old-2.tar.gz" },
          { key: "backups/#{game.id}/old-1.tar.gz" }
        ] }
      )
    end
  end
end
