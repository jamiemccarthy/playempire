# A recorded hit of a word from the non-switchable serious list in a stored
# message (AD7). Writing the row is what makes the hit discoverable for an
# admin later; the message itself is never altered or deleted, only masked on
# render. One row per (message, word).
class SeriousMatch < ApplicationRecord
  belongs_to :game
  belongs_to :message

  validates :word, presence: true
end
