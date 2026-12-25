# A cached animated slice of a finished game's history: a window of the
# world over a turn range, rendered once in a job to an animated GIF and served
# from the store thereafter. In a forum post it is a `sector` reference with a
# range of turns.
#
# The tuple (game, centre, turn range) is the cache key — unique on the table —
# so the same slice is rendered once for each look. The GIF itself is an Active
# Storage attachment backed by R2 in every environment except test (which uses
# the :test disk service).
class Slice < ApplicationRecord
  # Where the current look's files are kept. Change the number when
  # SliceRenderer draws differently, and each slice is drawn again when next seen.
  FOLDER = "sector-animations/2".freeze

  # The most turns one covers, so the most frames it has. The size of a frame is
  # fixed (WorldPicture::WINDOW_X and WINDOW_Y, SliceRenderer::SCALE).
  MAX_TURNS = 100

  belongs_to :game
  has_one_attached :file

  validates :centre_x, :centre_y, :turn_from, :turn_to, presence: true
  validates :centre_x, uniqueness: { scope: %i[game_id centre_y turn_from turn_to] }

  # Find the cached slice for a window/turn range, or create the empty record
  # the render job fills in. The unique index makes a concurrent create a
  # no-op rather than a second row.
  def self.for(game:, centre_x:, centre_y:, turn_from:, turn_to:)
    find_or_create_by!(
      game: game,
      centre_x: centre_x, centre_y: centre_y,
      turn_from: turn_from, turn_to: turn_to
    )
  end

  def drawn? = file.attached? && file.key.start_with?("#{FOLDER}/")

  # Cloudflare caches a file by the extension its address ends in, so the key
  # has one. The random part keeps a running game's unguessable.
  def attach_gif(gif)
    file.attach(io: StringIO.new(gif), key: "#{FOLDER}/#{SecureRandom.base58(28)}.gif",
                filename: "sector.gif", content_type: "image/gif")
  end
end
