require "rails_helper"

# Rendering an animated slice in a job and attaching it to its Slice record
# — the "render once, serve from cache" guarantee.
# R-51
RSpec.describe SliceRenderJob, type: :job do
  let(:game) { FactoryBot.create(:game, status: "finished", finished_at: Time.current) }
  let(:slice) do
    Slice.create!(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 1)
  end

  before do
    WorldSnapshot.capture!(
      game: game, turn: 1,
      tables: { "sect" => [ { "xloc" => 1, "yloc" => 1, "owner" => 1 } ],
                "nat" => [], "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )
  end

  it "renders and attaches the GIF once" do
    described_class.perform_now(slice)
    expect(slice.reload.file).to be_attached
    expect(slice.file.byte_size).to be_positive
  end

  it "draws a window of the slice's own size" do
    widths = [ slice, Slice.create!(game: game, centre_x: 1, centre_y: 1, size: 10, turn_from: 1, turn_to: 1) ].map do |each|
      described_class.perform_now(each)
      Vips::Image.new_from_buffer(each.reload.file.download, "").width
    end

    expect(widths.last).to be > widths.first * 1.5
  end

  it "is a no-op when the file is already attached (double-enqueue safety)" do
    described_class.perform_now(slice)
    first = slice.file.blob.id
    described_class.perform_now(slice.reload)

    expect(slice.reload.file.blob.id).to eq(first)
  end

  it "draws it again when the file is from an older look" do
    slice.file.attach(io: StringIO.new("old"), filename: "slice.gif", content_type: "image/gif")
    described_class.perform_now(slice)

    expect(slice.reload.file.key).to match(%r{\A#{Slice::FOLDER}/\w+\.gif\z})
  end

  it "leaves a slice whose upload failed not drawn, and draws it next time" do
    storage = ActiveStorage::Blob.service
    allow(storage).to receive(:upload).and_raise(ActiveStorage::Error, "storage is down")
    expect { described_class.perform_now(slice) }.to raise_error(ActiveStorage::Error)
    expect(slice.reload).to_not be_drawn

    allow(storage).to receive(:upload).and_call_original
    described_class.perform_now(slice)
    expect(slice.reload).to be_drawn
    expect(storage.exist?(slice.file.key)).to be(true)
  end

  # A post shows a drawn slice's image, and Cloudflare would remember that a file
  # which isn't there yet couldn't be found.
  it "isn't drawn until the file is stored" do
    drawn_during_upload = nil
    allow(ActiveStorage::Blob.service).to receive(:upload).and_wrap_original do |upload, *args, **options|
      drawn_during_upload = Slice.find(slice.id).drawn?
      upload.call(*args, **options)
    end
    described_class.perform_now(slice)

    expect(drawn_during_upload).to be(false)
    expect(slice.reload).to be_drawn
  end

  it "waits or runs at most once for each slice, and can be queued again after it finishes" do
    other = Slice.create!(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 2)
    allow(described_class).to receive(:queue_adapter).and_return(ActiveJob::QueueAdapters::SolidQueueAdapter.new)
    waiting = -> { SolidQueue::ReadyExecution.where(queue_name: "animations").count }

    3.times { described_class.perform_later(slice) }
    expect(waiting.call).to eq(1)
    described_class.perform_later(other)
    expect(waiting.call).to eq(2)
    expect(SolidQueue::Job.count).to eq(2)

    process = SolidQueue::Process.create!(kind: "Worker", last_heartbeat_at: Time.current, pid: 1, name: "worker-spec")
    SolidQueue::ReadyExecution.claim("animations", 1, process.id).each(&:perform)
    expect(slice.reload).to be_drawn
    expect { described_class.perform_later(slice) }.to change(&waiting).by(1)
  end
end
