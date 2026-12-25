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
    allow(ENV).to receive(:[]).with("AWS_ACCESS_KEY_ID").and_return("key")
    allow(ENV).to receive(:[]).with("AWS_SECRET_ACCESS_KEY").and_return("secret")
    allow(ENV).to receive(:[]).with("CLOUDFLARE_ACCOUNT_ID").and_return("acct")
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("BACKUP_BUCKET").and_return("bucket")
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

    it "raises, and uploads nothing, when no backup bucket is set" do
      allow(manager).to receive(:read_newest_archive)
        .and_return({ name: "20260913T142300Z.tar.gz", data: "gzip-data" })
      allow(ENV).to receive(:fetch).with("BACKUP_BUCKET").and_raise(KeyError)
      allow(s3_client).to receive(:put_object)

      expect { uploader.call }.to raise_error(KeyError)
      expect(s3_client).not_to have_received(:put_object)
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

    it "logs Docker's reason, reports it to Sentry, and returns false, when the archives can't be read" do
      allow(manager).to receive(:read_newest_archive)
        .and_raise(ContainerManager::Error, "Docker refused to create a reader for playempire-game-3: denied")
      allow(Rails.logger).to receive(:error)
      allow(Sentry).to receive(:capture_exception)

      expect(uploader.call).to be false
      expect(Rails.logger).to have_received(:error)
        .with("[r2-backup] alpha: Docker refused to create a reader for playempire-game-3: denied")
      expect(Sentry).to have_received(:capture_exception)
        .with(an_instance_of(ContainerManager::Error), extra: { game: "alpha", game_id: game.id })
    end

    it "logs R2's refusal, reports it to Sentry, and returns false, when the upload fails" do
      allow(manager).to receive(:read_newest_archive)
        .and_return(name: "20261018T145800Z.tar.gz", data: "gzip-bytes")
      allow(s3_client).to receive(:head_object)
        .and_raise(Aws::S3::Errors::Forbidden.new(Seahorse::Client::RequestContext.new, ""))
      allow(Rails.logger).to receive(:error)
      allow(Sentry).to receive(:capture_exception)

      expect(uploader.call).to be false
      expect(Rails.logger).to have_received(:error).with(/\A\[r2-backup\] alpha: upload failed: Aws::S3::Errors::Forbidden/)
      expect(Sentry).to have_received(:capture_exception)
        .with(an_instance_of(Aws::S3::Errors::Forbidden), extra: { game: "alpha", game_id: game.id })
      expect(game.reload.backup_uploaded_at).to be_nil
    end

    it "returns false when the game has no container_name, even with an empire_host" do
      game.update!(container_name: nil, empire_host: "empire-orphan")

      expect(uploader.call).to be false
    end

    it "prunes old archives past the keep count" do
      stub_const("GameOptions::BACKUP_KEEP", "2")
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

  describe "#download_newest" do
    it "saves the newest archive where only its owner can read it" do
      allow(s3_client).to receive(:list_objects_v2).with(bucket: "bucket", prefix: "backups/#{game.id}/")
        .and_return(double(contents: %w[20260913T142300Z 20260914T142300Z 20260912T142300Z].map { |time|
          double(key: "backups/#{game.id}/#{time}.tar.gz")
        }))
      allow(s3_client).to receive(:get_object).with(bucket: "bucket", key: "backups/#{game.id}/20260914T142300Z.tar.gz")
        .and_return(double(body: StringIO.new("gzip-data")))

      Dir.mktmpdir(nil, Rails.root.join("tmp")) do |directory|
        path = uploader.download_newest(directory)

        expect(path).to eq("#{directory}/20260914T142300Z.tar.gz")
        expect(File.binread(path)).to eq("gzip-data")
        expect(File.stat(path).mode & 0o777).to eq(0o600)
      end
    end

    it "is nil when R2 has none" do
      allow(s3_client).to receive(:list_objects_v2).and_return(double(contents: []))

      expect(uploader.download_newest("/nowhere")).to be_nil
    end
  end
end
