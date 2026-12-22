# Masks listed words in free-form text, applied only at render time (D-41).
#
# The stored body is untouched — a message keeps exactly what its sender wrote,
# so nothing reported or serious is ever destroyed; this is purely the view a
# reader gets. Two lists, held in the `words` table and edited by an admin in
# the Rails console, with different consequences:
#
#   replaceable — a reading preference. Whether it masks is the reader's
#                 per-player switch (`User#mask_language`, passed in here as
#                 `mask_words:`), on by default.
#   serious     — not switchable. Always masked, and callers that store a
#                 message use #serious_matches to record the hits for an admin.
#
# Every replacement replaces a matched word with Xs of the same length, so the
# masking never changes how much text there is.
class Masking
  def self.mask(text, mask_words: true)
    lists = mask_words ? replaceable + serious : serious
    masked = text.to_s.dup
    lists.each do |word|
      masked.gsub!(/\b#{Regexp.escape(word)}\b/i) { "X" * Regexp.last_match(0).length }
    end
    masked
  end

  # Whether any word in the text begins with a word on either list, whatever
  # follows it: with "darn" listed, "darn2" and "the-darnedest" do. Stricter
  # than #mask, for the names that are refused rather than masked: games', ships'
  # and players' display names (D-41, D-66, D-85).
  def self.listed_prefix?(text)
    (replaceable + serious).any? { |word| text.to_s.match?(/\b#{Regexp.escape(word)}/i) }
  end

  # The distinct serious-list words present in a string, for recording hits.
  def self.serious_matches(text)
    serious.select { |word| text.to_s.match?(/\b#{Regexp.escape(word)}\b/i) }
  end

  # Read fresh from the database each call, so a console edit takes effect
  # immediately. The lists are a handful of short rows, so the simplicity is
  # worth the query.
  def self.replaceable = Word.replaceable.pluck(:word)
  def self.serious = Word.serious.pluck(:word)
end
