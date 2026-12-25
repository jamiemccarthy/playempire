require "vips"

# Renders an animated slice of a game's history to an animated GIF: a
# window of the world over a turn range, one frame per turn, served from cache
# rather than rendered on a page view.
#
# Each frame is the picture a page's map shows (WorldPicture). Every shape and
# letter becomes a small grayscale mask once, and libvips paints a color through
# it wherever it goes. Drawing the frame as an SVG would be simpler, but Active
# Storage turns off libvips's SVG reader, which isn't safe with uploaded files.
#
# The colors below repeat the `--pe-world-*` and `--pe-text-secondary` tokens and the mixing in
# `.pe-world__sector`, because an image can't read a CSS variable. This is the
# one intended exception to "never use a palette value in a component".
class SliceRenderer
  # Image pixels to one unit of WorldPicture's, at the usual size and above. A
  # larger window makes a larger image. A smaller one makes an image as wide as
  # the usual, with everything in it drawn larger.
  SCALE = 1.8
  FRAME_MS = 500

  # Debian's libvips package brings DejaVu; the first is used where it exists.
  FONT = "IBM Plex Mono, DejaVu Sans Mono, monospace"
  LETTER_SIZE = 9
  NAME_SIZE = 8
  CAPTION_SIZE = 6.5
  # The strip under the map that says which turn it is, in image pixels.
  CAPTION_HEIGHT = 24
  CAPTION_LEFT = 8
  # How finely a mask's edges are smoothed: this many samples each way a pixel.
  SAMPLES = 4

  BASE = [ 7, 12, 20 ].freeze
  PAPER = [ 216, 207, 184 ].freeze
  CAPTION = [ 143, 150, 131 ].freeze
  LINE = [ 34, 48, 74 ].freeze
  SEA_SHALLOW = [ 38, 96, 120 ].freeze
  LAND = [ 143, 150, 131 ].freeze
  COUNTRIES = [
    [ 78, 197, 217 ], [ 232, 163, 61 ], [ 111, 125, 255 ], [ 216, 207, 184 ],
    [ 228, 120, 95 ], [ 185, 140, 220 ], [ 170, 200, 80 ], [ 214, 140, 170 ]
  ].freeze

  # Returns animated GIF bytes for the window over the inclusive turn range.
  def self.render(game:, centre_x:, centre_y:, turn_from:, turn_to:, size: WorldPicture::USUAL_SIZE)
    new(game: game, centre_x: centre_x, centre_y: centre_y, size: size,
        turn_from: turn_from, turn_to: turn_to).render
  end

  def initialize(game:, centre_x:, centre_y:, size:, turn_from:, turn_to:)
    @game = game
    @centre_x = centre_x
    @centre_y = centre_y
    @size = size
    @turn_from = turn_from
    @turn_to = turn_to
    # The same for every frame, whatever sectors a frame has.
    reach_x = reach_across(size)
    reach_y = size * WorldPicture::STEP_Y + WorldPicture::RADIUS
    @scale = SCALE * [ reach_across(WorldPicture::USUAL_SIZE).fdiv(reach_x), 1 ].max
    @left = centre_x * WorldPicture::STEP_X - reach_x
    @top = centre_y * WorldPicture::STEP_Y - reach_y
    @width = (2 * reach_x * @scale).round
    @map_height = (2 * reach_y * @scale).round
    @height = @map_height + CAPTION_HEIGHT
    @masks = {}
  end

  def render
    turns = @turn_from..@turn_to
    raise ArgumentError, "a slice needs at least one turn" if turns.none?

    drawn = {}
    WorldSnapshot.each_state(game: @game, turns: turns) do |snapshot, state|
      drawn[snapshot.turn] = frame_image(snapshot.turn, GameReferenceResolver.window(@game, @centre_x, @centre_y, @size, state))
    end
    frames = turns.map { |turn| drawn[turn] || frame_image(turn, nil) }

    stacked = Vips::Image.arrayjoin(frames, across: 1).mutate do |image|
      image.set_type!(Vips::ARRAY_INT_TYPE, "delay", [ FRAME_MS ] * frames.size)
    end
    stacked.write_to_buffer(".gif", page_height: @height, dither: 0)
  end

  private

  # From the center of a window to its side, a whole hex past the last center.
  def reach_across(size) = (2 * size + 1) * WorldPicture::STEP_X

  # One turn's window as an RGB image. A turn the game never captured has no
  # picture and draws as empty sea, which keeps it visible rather than replaying
  # the picture before.
  def frame_image(turn, picture)
    blank = Vips::Image.black(@width, @height).new_from_image(BASE).cast("uchar").copy(interpretation: "srgb")

    blank.mutate do |image|
      draw(image, picture) if picture
      draw_caption(image, turn)
    end
  end

  # Drawn into the picture because a page can't tell which frame a GIF is on.
  # The turn is padded to the width of the last one, and the font gives every
  # character the same width, so only the number changes from frame to frame.
  def draw_caption(image, turn)
    rest = " · turn #{turn.to_s.rjust(@turn_to.to_s.size)} · around (#{@centre_x}, #{@centre_y})"
    mask = text_mask("#{@game.name.truncate(caption_room - rest.size, omission: "…")}#{rest}", "", CAPTION_SIZE, scale: SCALE)
    image.draw_rect!(BASE, 0, @map_height, @width, CAPTION_HEIGHT, fill: true)
    image.draw_mask!(CAPTION, mask, CAPTION_LEFT, @map_height + (CAPTION_HEIGHT - mask.height) / 2)
  end

  # How many characters fit across the strip.
  def caption_room
    @caption_room ||= ((@width - 2 * CAPTION_LEFT) * 20 / text_mask("M" * 20, "", CAPTION_SIZE, scale: SCALE).width.to_f).floor
  end

  def draw(image, picture)
    picture.sectors.each { |sector| draw_sector(image, sector) }
    picture.names.each do |name|
      draw_edged(image, text_mask(name.text, "bold", NAME_SIZE), light(name.owner), name.left, name.top)
    end
    picture.units.each do |unit|
      shape = WorldPicture::UNIT_SHAPES.fetch(unit.kind)
      draw_edged(image, shape_mask(shape), light(unit.owner), unit.left, unit.top)
    end
  end

  # The hex in its edge's color, a slightly smaller one inside it, the letter.
  def draw_sector(image, sector)
    fill, edge, ink = colors(sector)
    paint(image, shape_mask([ WorldPicture::HEX ]), edge, sector.left, sector.top)
    paint(image, shape_mask([ WorldPicture::HEX ], size: 0.93), fill, sector.left, sector.top)
    paint(image, text_mask(sector.glyph, "", LETTER_SIZE), ink, sector.left, sector.top)
  end

  # With a dark line around it, so it shows on any color.
  def draw_edged(image, mask, color, left, top)
    [ -1, 0, 1 ].product([ -1, 0, 1 ]).each { |across, down| paint(image, mask, BASE, left, top, across, down) }
    paint(image, mask, color, left, top)
  end

  # Paints the color through the mask, centered on a place in the picture.
  def paint(image, mask, color, left, top, across = 0, down = 0)
    image.draw_mask!(color, mask,
                     ((left - @left) * @scale - mask.width / 2.0).round + across,
                     ((top - @top) * @scale - mask.height / 2.0).round + down)
  end

  # The caption is the same size in every image, so it has a scale of its own.
  def text_mask(text, weight, size, scale: @scale)
    @masks[[ text, weight, size, scale ]] ||=
      Vips::Image.text(ERB::Util.html_escape(text), font: "#{FONT} #{weight} #{size}", dpi: (72 * scale).round).copy_memory
  end

  # Polygons around 0,0 as a mask, whose center is 0,0.
  def shape_mask(polygons, size: 1)
    @masks[[ polygons, size ]] ||= begin
      reach = (polygons.flatten.map(&:abs).max * @scale * size).ceil
      cells = -reach...reach
      pixels = cells.flat_map do |down|
        cells.map do |across|
          inside = samples.count do |x, y|
            polygons.any? { |points| inside?(points, (across + x) / (@scale * size), (down + y) / (@scale * size)) }
          end
          inside * 255 / samples.size
        end
      end
      Vips::Image.new_from_memory_copy(pixels.pack("C*"), cells.size, cells.size, 1, "uchar")
    end
  end

  def samples
    @samples ||= Array.new(SAMPLES) { |i| (i + 0.5) / SAMPLES }.then { |steps| steps.product(steps) }
  end

  # Whether a line going right from x, y crosses the polygon's edges an odd
  # number of times.
  def inside?(points, x, y)
    points.each_with_index.count do |(x1, y1), i|
      x2, y2 = points[i - 1]
      (y1 > y) != (y2 > y) && x < (x2 - x1) * (y - y1) / (y2 - y1).to_f + x1
    end.odd?
  end

  # A sector's fill, edge and letter.
  def colors(sector)
    level = sector.level / 100.0
    if sector.owner.positive?
      color = country(sector.owner)
      [ mix(BASE, color, 0.16 + 0.78 * level), mix(BASE, color, 0.9), level > 0.55 ? BASE : PAPER ]
    elsif sector.glyph == WorldPicture::SEA
      fill = mix(BASE, SEA_SHALLOW, 0.08 + 0.62 * level)
      [ fill, mix(fill, LINE, 0.6), mix(fill, SEA_SHALLOW, 0.5) ]
    else
      [ mix(BASE, LAND, 0.1 + 0.42 * level), mix(BASE, LAND, 0.52), mix(BASE, LAND, 0.8) ]
    end
  end

  def country(number) = COUNTRIES.fetch(WorldPicture.color(number) - 1)
  def light(number) = mix(country(number), PAPER, 0.35)

  # `amount` of `over` painted on `under`.
  def mix(under, over, amount) = under.zip(over).map { |u, o| (u + (o - u) * amount).round }
end
