# A word from the non-switchable serious list makes text a player typed visible to
# moderation (D-41). The text is kept whole; only its rendering is masked.
# Recorded in the same transaction so the flag cannot be lost.
#
# The host supplies `moderated_text` (`body`, unless it says otherwise),
# `moderation_author_name`, `serious_matches`, and `game` (nil where there is
# none, as forum text has none). One serious-match row per distinct word.
module RecordsSeriousMatches
  extend ActiveSupport::Concern

  included do
    after_create :record_serious_matches
  end

  def moderated_text = body

  private

  def record_serious_matches
    Masking.serious_matches(moderated_text).uniq.each do |word|
      serious_matches.create!(game: game, word: word)
    end
  end
end
