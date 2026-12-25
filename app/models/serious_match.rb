# A recorded hit of a word from the non-switchable serious list in stored text
# (D-41). Writing the row is what makes the hit discoverable for an admin later;
# the text itself is never altered or deleted, only masked on render. One row
# per (recordable, word), where the recordable is an in-game Message, a typed
# Command, a ForumThread (for its title) or a ForumPost — one word list and one
# admin queue serve them all.
class SeriousMatch < ApplicationRecord
  belongs_to :recordable, polymorphic: true
  # A forum post is not in a game, so game is optional.
  belongs_to :game, optional: true

  validates :word, presence: true

  # An item the admin has not worked through yet.
  scope :unresolved, -> { where(resolved_at: nil) }

  def resolved? = resolved_at.present?
end
