require "vips"

# Renders an animated slice of a game's history to an animated GIF (AE5): a
# window of the world over a turn range, one frame per turn, served from cache
# rather than rendered on a page view.
#
# The pixels come from the captured snapshots (`GameReferenceResolver.window_state`,
# itself fed by `WorldSnapshot.reconstruct`), never from a live game. Frames are
# stacked with libvips and written as an animated GIF.
#
# The palette below repeats the `--pe-palette-*` pigments from the styleguide.
# Those tokens exist for SCSS components; an animated image is content, not a
# component, so it carries its own copy of the chart-appropriate colours. This
# is the one intended exception to "never use a palette value in a component" —
# a rendered image cannot read a CSS variable.
class SliceRenderer
  # Pixels per sector cell and the graticule gap around each cell, so a 7×7
  # window renders at a legible size without scaling.
  CELL = 22
  GAP = 2

  # One colour per country, assigned by cnum; unclaimed sectors are the sea.
  COUNTRY_COLOURS = %i[cyan ochre magenta amber paper signal_red pencil].freeze
  COLOURS = {
    cyan: [  78, 197, 217 ],
    ochre: [ 193, 154,  79 ],
    magenta: [ 255,  61, 139 ],
    amber: [ 232, 163,  61 ],
    paper: [ 216, 207, 184 ],
    signal_red: [ 228,  72,  63 ],
    pencil: [ 143, 150, 131 ],
    graticule: [  34,  48,  74 ],
    sea: [   7,  12,  20 ]
  }.freeze

  GIF_DELAY = 500 # centiseconds per frame

  # Returns animated GIF bytes for the window over the inclusive turn range.
  def self.render(game:, centre_x:, centre_y:, turn_from:, turn_to:)
    new(game: game, centre_x: centre_x, centre_y: centre_y,
        turn_from: turn_from, turn_to: turn_to).render
  end

  def initialize(game:, centre_x:, centre_y:, turn_from:, turn_to:)
    @game = game
    @centre_x = centre_x
    @centre_y = centre_y
    @turn_from = turn_from
    @turn_to = turn_to
    cells = 2 * GameReferenceResolver::SECTOR_RADIUS + 1
    @side = cells * CELL + (cells + 1) * GAP
  end

  def render
    frames = (@turn_from..@turn_to).map { |turn| frame_image(turn) }
    raise ArgumentError, "a slice needs at least one turn" if frames.empty?

    stacked = Vips::Image.arrayjoin(frames, across: 1)
    stacked.set_type(Vips::ARRAY_INT_TYPE, "gif-delay", [ GIF_DELAY ] * frames.size)
    stacked.write_to_buffer(".gif", page_height: @side, dither: 0)
  end

  private

  # One turn's window as an RGB image. A turn the game never captured — so
  # reconstructing would silently reuse a neighbouring state — draws a distinct
  # blank sea frame. That keeps a missing turn visible rather than replaying the
  # picture before it, and keeps consecutive frames non-identical so the GIF
  # writer keeps them as separate pages.
  def frame_image(turn)
    captured = WorldSnapshot.exists?(game: @game, turn: turn)
    return blank_image if !captured

    state = GameReferenceResolver.window_state(@game, @centre_x, @centre_y, turn)
    colours = state ? state[:grid].map { |row| row.map { |_x, _y, sect| cell_colour(sect) } } : nil

    pixels = (0...@side).flat_map do |py|
      (0...@side).flat_map do |px|
        if in_gap?(py) || in_gap?(px)
          COLOURS[:graticule]
        elsif colours
          row, col = grid_index(py), grid_index(px)
          colours.dig(row, col) || COLOURS[:sea]
        else
          COLOURS[:sea]
        end
      end
    end

    Vips::Image.new_from_memory(pixels.pack("C*"), @side, @side, 3, "uchar")
  end

  def blank_image
    pixels = [ COLOURS[:sea] ] * (@side * @side)
    Vips::Image.new_from_memory(pixels.flatten.pack("C*"), @side, @side, 3, "uchar")
  end

  def cell_colour(sect)
    owner = sect && sect["owner"].to_i
    return COLOURS[:sea] if owner.nil? || owner <= 0

    COLOURS[COUNTRY_COLOURS[owner - 1] || COUNTRY_COLOURS[0]]
  end

  def in_gap?(pos)
    pos % (CELL + GAP) >= CELL
  end

  def grid_index(pos)
    pos / (CELL + GAP)
  end
end
