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
end
