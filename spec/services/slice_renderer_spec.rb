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
    expect(image.get("delay")).to eq([ described_class::FRAME_MS ] * 2)
    # A row of 11 whole hexes, 5 rows either side of the middle one, and the caption.
    expect([ image.width, image.height ]).to eq([ 343, 330 ])
  end

  it "makes a smaller window as wide as the usual one, and a larger window wider" do
    capture_turn(1, [ sect(1, 1, owner: 1).merge("des" => 4), sect(3, 1) ])

    sizes, hexes = [ 2, 3, 5, 10 ].map do |size|
      gif = described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 1, size: size)
      image = Vips::Image.new_from_buffer(gif, "").extract_band(0, n: 3)
      middle = image.crop(0, (image.height - described_class::CAPTION_HEIGHT) / 2, image.width, 1)
      drawn = (middle != described_class::BASE).bandor
      [ [ image.width, image.height ], drawn.avg / 255 * image.width ]
    end.transpose

    expect(sizes.map(&:first)).to match([ be_within(1).of(343), be_within(1).of(343), 343, 655 ])
    expect(sizes.map(&:last)).to all(be_between(300, 640))
    # The two sectors take up as much of the width as the window's size says.
    expect(hexes[0]).to be_within(6).of(hexes[2] * 11 / 5)
    expect(hexes[3]).to be_within(3).of(hexes[2])
  end

  it "counts the turns in the caption, moving nothing but the number" do
    (9..11).each { |turn| capture_turn(turn, [ sect(1, 1, owner: 1) ]) }
    gif = described_class.render(game: game, centre_x: -15, centre_y: 9, turn_from: 9, turn_to: 11)

    frames = Vips::Image.new_from_buffer(gif, "", n: -1).extract_band(0, n: 3)
    strips = Array.new(3) { |i| frames.crop(0, i * 330 + 306, 343, 24) }
    changed = strips.each_cons(2).map { |before, after| (before != after).bandor.find_trim(threshold: 1, background: 0) }

    number = strips.first.width / 50.0 * 3
    expect(changed.map { |_left, _top, width, _height| width }).to all(be_between(1, number))
  end

  it "shortens a long game name rather than running off the edge" do
    game.update!(name: "a-very-long-name-for-a-game-ok")
    capture_turn(1, [ sect(1, 1, owner: 1) ])
    strip = Vips::Image.new_from_buffer(described_class.render(game: game, centre_x: -64, centre_y: -32, turn_from: 1, turn_to: 1), "")
                       .crop(343 - described_class::CAPTION_LEFT + 1, 306, described_class::CAPTION_LEFT - 1, 24)

    expect(strip.extract_band(0, n: 3).hist_find.max).to eq(strip.width * strip.height)
  end

  it "omits a turn the game has no snapshot for, drawing a blank frame in its place" do
    capture_turn(1, [ sect(1, 1, owner: 1) ])
    # Turn 2 is never captured, so the slice over 1..3 spans a missing middle.
    capture_turn(3, [ sect(1, 1) ])

    gif = described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 3)

    require "vips"
    expect(Vips::Image.new_from_buffer(gif, "").get("n-pages")).to eq(3)
  end

  it "reads each snapshot once, however many turns it draws" do
    (1..4).each { |turn| capture_turn(turn, [ sect(1, 1, owner: turn) ]) }
    expect(WorldSnapshot).not_to receive(:reconstruct)
    unzipped = 0
    allow(WorldSnapshot).to receive(:gunzip).and_wrap_original { |original, *args| unzipped += 1; original.call(*args) }

    described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 2, turn_to: 4)

    expect(unzipped).to eq(4) # turn 1 is the full snapshot that the others build on
  end

  it "colors land nobody owns apart from the sea and from a country's" do
    capture_turn(1, [ sect(1, 1, owner: 1).merge("des" => 4), sect(5, 1).merge("des" => 4), sect(9, 1).merge("des" => 0) ])

    gif = described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 1)

    # Above each sector's letter, inside its hex.
    image = Vips::Image.new_from_buffer(gif, "")
    colors = [ 0, 4, 8 ].map { |across| image.getpoint(343 / 2 + (across * WorldPicture::STEP_X * 1.8).round, 153 - 10).first(3) }
    expect(colors.uniq.size).to eq(3)
    expect(colors).not_to include(described_class::BASE)
  end

  it "draws a country's land brighter the more there is on it" do
    bare = sect(1, 1, owner: 1).merge("des" => 4, "effic" => 0)
    capture_turn(1, [ bare, bare.merge("xloc" => 5, "effic" => 100, "civil" => 1000, "milit" => 500) ])

    image = Vips::Image.new_from_buffer(described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 1, turn_to: 1), "")
    bare, full = [ 0, 4 ].map { |across| image.getpoint(343 / 2 + (across * WorldPicture::STEP_X * 1.8).round, 153 - 10).first(3).sum }
    expect(full).to be > 2 * bare
  end

  it "raises when the range is empty" do
    expect {
      described_class.render(game: game, centre_x: 1, centre_y: 1, turn_from: 3, turn_to: 2)
    }.to raise_error(ArgumentError)
  end
end
