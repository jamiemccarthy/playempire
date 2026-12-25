# One country's player saying they want nothing to do with another's, stored
# per pair and permanent across games (D-41). A block is mutual — a block in
# either direction stops mail flowing between the two players — so both the
# model's lookup and the Dealer's check treat the pair as unordered.
class Block < ApplicationRecord
  belongs_to :blocker, class_name: "User"
  belongs_to :blocked, class_name: "User"

  validate :cannot_block_self

  # Whether a block exists between two users in either direction.
  def self.between?(first, second)
    exists?(blocker: first, blocked: second) || exists?(blocker: second, blocked: first)
  end

  # Record a block, ignoring nothing-to-do cases (either user absent, or them
  # being the same person) without raising. When two requests place the same block
  # at once, the unique index stops the second and it finds the first's row; a
  # uniqueness validation would raise before that.
  def self.place(blocker, blocked)
    return if blocker.nil? || blocked.nil? || blocker == blocked
    return if between?(blocker, blocked)

    create_or_find_by!(blocker: blocker, blocked: blocked)
  end

  # Remove any block between two users, in either direction.
  def self.remove(blocker, blocked)
    return if blocker.nil? || blocked.nil?

    where(
      "(blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)",
      blocker.id, blocked.id, blocked.id, blocker.id
    ).delete_all
  end

  private

  def cannot_block_self
    errors.add(:blocked, "can't block yourself") if blocker == blocked
  end
end
