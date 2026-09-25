# Shared by Message and ForumPost (AE2): a word from the non-switchable serious
# list makes the body visible to moderation (AD7). The body is kept whole; only
# its rendering is masked. Recorded in the same transaction so the flag cannot
# be lost.
#
# The host supplies `body` (the text) and `game` (or nil where there is none,
# as a forum post has none). One serious-match row per distinct word.
module RecordsSeriousMatches
  extend ActiveSupport::Concern

  included do
    after_create :record_serious_matches
  end

  private

  def record_serious_matches
    Masking.serious_matches(body).uniq.each do |word|
      serious_matches.create!(game: game, word: word)
    end
  end
end
