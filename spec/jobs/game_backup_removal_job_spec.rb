require "rails_helper"

# R-165
RSpec.describe GameBackupRemovalJob, type: :job do
  let(:s3_client) { instance_double(Aws::S3::Client) }

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("BACKUP_BUCKET").and_return("private-bucket")
    allow(Aws::S3::Client).to receive(:new).and_return(s3_client)
    allow(s3_client).to receive(:list_objects_v2).with(bucket: "private-bucket", prefix: "backups/7/")
      .and_return(double(contents: [ double(key: "backups/7/a.tar.gz"), double(key: "backups/7/b.tar.gz") ]))
  end

  it "deletes every archive under the destroyed game's id" do
    allow(s3_client).to receive(:delete_objects).and_return(double(errors: []))

    described_class.perform_now(7)

    expect(s3_client).to have_received(:delete_objects).with(
      bucket: "private-bucket",
      delete: { objects: [ { key: "backups/7/a.tar.gz" }, { key: "backups/7/b.tar.gz" } ] }
    )
  end

  it "does nothing when there are none" do
    allow(s3_client).to receive(:list_objects_v2).and_return(double(contents: []))

    expect { described_class.perform_now(7) }.not_to raise_error
  end

  it "is retried when R2 refuses, or leaves some undeleted" do
    allow(s3_client).to receive(:delete_objects).and_raise(Aws::S3::Errors::ServiceError.new(nil, "refused"))
    expect { described_class.perform_now(7) }.to have_enqueued_job(described_class).with(7)

    allow(s3_client).to receive(:delete_objects).and_return(double(errors: [ double(key: "backups/7/a.tar.gz") ]))
    expect { described_class.perform_now(7) }.to have_enqueued_job(described_class).with(7)
  end

  it "refuses a game that still exists, and an id that isn't a number" do
    game = FactoryBot.create(:game)

    expect { described_class.perform_now(game.id) }.to raise_error(ArgumentError, /still exists/)
    expect { described_class.perform_now("") }.to raise_error(ArgumentError)
    expect(s3_client).not_to have_received(:list_objects_v2)
  end
end
