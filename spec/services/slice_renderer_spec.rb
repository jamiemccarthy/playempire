require "rails_helper"

# The animated slice renderer: a window of a finished game over a turn
# range, written as an animated GIF via libvips. The upshot worth pinning is
# the frame count — a single-frame GIF means the animation step silently broke.
# R-51
RSpec.describe SliceRenderer, type: :service do
  let(:game) { FactoryBot.create(:game, status: "finished", finished_at: Time.current) }

  def sect(x, y, owner: 0)
    { "xloc" => x, "yloc" => y, "owner" => owner, "effic" => 100 }
  end

  def capture_turn(turn, sects)
    WorldSnapshot.capture!(
      game: game, turn: turn,
      tables: { "sect" => sects, "nat" => [ { "cnum" => 1, "cname" => "Freedonia" } ],
                "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )
  end

  it "renders an animated GIF with one frame per turn" do
    capture_turn(1, [ sect(1, 1, owner: 1) ])
    capture_turn(2, [ sect(1, 1) ])

    gif = described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 2)

    require "vips"
    image = Vips::Image.new_from_buffer(gif, "")
    expect(image.get("n-pages")).to eq(2)
    # 7 cells across × 22px + 8 gaps × 2px = 170 square.
    expect(image.width).to eq(170)
    expect(image.height).to eq(170)
  end

  it "omits a turn the game has no snapshot for, drawing a blank frame in its place" do
    capture_turn(1, [ sect(1, 1, owner: 1) ])
    # Turn 2 is never captured, so the slice over 1..3 spans a missing middle.
    capture_turn(3, [ sect(1, 1) ])

    gif = described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 3)

    require "vips"
    expect(Vips::Image.new_from_buffer(gif, "").get("n-pages")).to eq(3)
  end

  it "raises when the range is empty" do
    expect {
      described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 3, turn_to: 2)
    }.to raise_error(ArgumentError)
  end
end
