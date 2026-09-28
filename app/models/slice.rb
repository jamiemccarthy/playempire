# A cached animated slice of a finished game's history (AE5): a window of the
# world over a turn range, rendered once in a job to an animated GIF and served
# from the store thereafter.
#
# The tuple (game, centre, turn range) is the cache key — unique on the table —
# so the same slice is rendered at most once. The GIF itself is an Active
# Storage attachment backed by R2 in every environment except test (which uses
# the :test disk service).
class Slice < ApplicationRecord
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
end
