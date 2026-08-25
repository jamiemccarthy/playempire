# The full "telnet in a browser" transcript for one country, so the play page
# can restore it on load instead of starting blank. Every line that reaches a
# player's transcript — their own commands and the server's replies alike —
# is appended here by ScrollbackCapture as it happens.
#
# `recent` holds everything appended since the last sweep; `archive` holds
# everything before that, gzipped. ScrollbackSweepJob moves `recent` into
# `archive` once it grows past SWEEP_THRESHOLD, so decompressing happens only
# a few dozen times a game rather than on every append.
class Scrollback < ApplicationRecord
  belongs_to :country

  validates :country, presence: true, uniqueness: true

  SWEEP_THRESHOLD = 4.kilobytes

  def self.append!(country:, text:)
    return if text.blank?

    row = find_by(country_id: country.id) || create_or_find_by!(country_id: country.id)
    where(id: row.id).update_all([ "recent = recent || ?", text ])
  end

  # The transcript so far, oldest first.
  def full_text = "#{self.class.gunzip(archive)}#{recent}"

  def due_for_sweep? = recent.bytesize > SWEEP_THRESHOLD

  # Moves `recent` into `archive`. Call only with the row already locked
  # (`lock!`) — the read-modify-write here assumes nothing else can append or
  # sweep concurrently.
  def sweep!
    update!(archive: self.class.gzip(full_text), recent: "")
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
