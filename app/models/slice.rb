# A cached animated slice of a finished game's history: a window of the
# world over a turn range, rendered once in a job to an animated GIF and served
# from the store thereafter. In a forum post it is a `sector` reference with a
# range of turns.
#
# The tuple (game, centre, size, turn range) is the cache key — unique on the table —
# so the same slice is rendered once for each look. The GIF itself is an Active
# Storage attachment backed by R2 in every environment except test (which uses
# the :test disk service).
class Slice < ApplicationRecord
  # Where the current look's files are kept. Change the number when
  # SliceRenderer draws differently, and each slice is drawn again when next seen.
  FOLDER = "sector-animations/3".freeze

  # The most turns one covers, so the most frames it has.
  MAX_TURNS = 100

  # Past this many, a game gets no new ones, so that its files can't grow without
  # limit: anyone who can post can ask for any sector, size and turns.
  MOST_PER_GAME = 200

  belongs_to :game
  has_one_attached :file

  validates :centre_x, :centre_y, :size, :turn_from, :turn_to, presence: true
  validates :centre_x, uniqueness: { scope: %i[game_id centre_y size turn_from turn_to] }

  # Find the cached slice for a window/turn range, or create the empty record
  # the render job fills in. The unique index makes a concurrent create a
  # no-op rather than a second row.
  def self.for(game:, centre_x:, centre_y:, size:, turn_from:, turn_to:)
    find_or_create_by!(
      game: game,
      centre_x: centre_x, centre_y: centre_y, size: size,
      turn_from: turn_from, turn_to: turn_to
    )
  end

  def drawn? = file.attached? && file.key.start_with?("#{FOLDER}/")

  # Cloudflare caches a file by the extension its address ends in, so the key
  # has one. The random part gives a file drawn again a new address, so nobody is
  # shown a cached copy of the old one.
  #
  # The file is stored before it is attached, so a slice is never drawn without
  # its file: `file.attach(io: ...)` would save the attachment first.
  def attach_gif(gif)
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new(gif), key: "#{FOLDER}/#{SecureRandom.base58(28)}.gif",
      filename: "sector.gif", content_type: "image/gif"
    )
    file.attach(blob)
  end
end
