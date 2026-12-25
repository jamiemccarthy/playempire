# The full "telnet in a browser" transcript for one country, so the play page
# can restore it on load instead of starting blank. Every line that reaches a
# player's transcript — their own commands and the server's replies alike —
# is appended here by ScrollbackCapture as it happens.
#
# `recent` holds everything appended since the last sweep; `archive` holds
# everything before that, gzipped. ScrollbackSweepJob moves `recent` into
# `archive` once it grows past SWEEP_THRESHOLD, so decompressing happens only
# a few dozen times a game rather than on every append.
#
# The text only ever grows, so a byte offset into it (a position) always names
# the same place. `archived_bytes`, the size of the unzipped archive, is what
# lets a position be worked out without unzipping. The play page uses positions
# to tell which output it has missed (transcript_controller.js).
class Scrollback < ApplicationRecord
  belongs_to :country

  # No uniqueness validation: the unique index is what `append!` relies on when
  # two requests create the same row at once, and a validation would raise first.
  validates :country, presence: true

  SWEEP_THRESHOLD = 4.kilobytes

  # Returns the positions the text runs between, as a range, or nil for blank
  # text, which isn't saved. The row lock the update takes means that each
  # append starts where the one before it ended.
  def self.append!(country:, text:)
    return if text.blank?

    row = find_by(country_id: country.id) || create_or_find_by!(country_id: country.id)
    # exec_query rather than select_value, which would answer a repeat of the
    # same append from the query cache without running it.
    sql = sanitize_sql([ <<~SQL.squish, { text: text, id: row.id } ])
      UPDATE scrollbacks SET recent = recent || :text WHERE id = :id
      RETURNING archived_bytes + octet_length(recent) AS position
    SQL
    to = with_connection { |connection| connection.exec_query(sql, "Scrollback Append") }.first&.fetch("position")
    (to - text.bytesize)...to if to
  end

  # The transcript so far, oldest first.
  def full_text = "#{self.class.gunzip(archive)}#{recent}"

  # Where the text ends now.
  def position = archived_bytes + recent.bytesize

  # What was appended after a position. Positions come back from a browser, so
  # one that falls inside a character is tolerated.
  def text_after(after)
    text = after >= archived_bytes ? recent.byteslice((after - archived_bytes)..) : full_text.byteslice(after..)
    text.to_s.scrub
  end

  def due_for_sweep? = recent.bytesize > SWEEP_THRESHOLD

  # Moves `recent` into `archive`. Call only with the row already locked
  # (`lock!`) — the read-modify-write here assumes nothing else can append or
  # sweep concurrently.
  def sweep!
    text = full_text
    update!(archive: self.class.gzip(text), archived_bytes: text.bytesize, recent: "")
  end

  def self.gzip(text)
    io = StringIO.new(String.new(encoding: Encoding::ASCII_8BIT))
    Zlib::GzipWriter.wrap(io) { |gz| gz.write(text) }
    io.string
  end

  def self.gunzip(blob)
    return "" if blob.nil? || blob.empty?

    Zlib::GzipReader.new(StringIO.new(blob)).read
  end
end
