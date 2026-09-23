require "zlib"
require "stringio"
require "json"

# One command a player ran, in order, with the output it produced. The gateway
# records each command in the live player path — redacting any password and
# excluding silent keepalives, password-bearing edits, and answers to a running
# command's questions — and posts it to Rails riding on the same output batch
# that fed the transcript. This model is the durable copy of that journal.
#
# `command` is the redacted command line. `output` is the gzipped JSON array of
# the batch lines the gateway paired with the command. `sequence` orders a
# country's commands and, with (game, country, sequence) as a unique key, makes
# a duplicated gateway post a no-op rather than a second row. `turn` is the
# game turn at ingest, stamped from the Game row; `kind` distinguishes a command
# forwarded to Empire from one the gateway intercepted and answered itself.
class Command < ApplicationRecord
  enum :kind, { command: 0, intercepted: 1 }, scopes: true

  belongs_to :game
  belongs_to :country

  validates :sequence, presence: true, uniqueness: { scope: %i[game country] }
  validates :issued_at, presence: true
  validates :command, presence: true
  validates :output, presence: true

  def parsed_output
    JSON.parse(self.class.gunzip(output))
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
