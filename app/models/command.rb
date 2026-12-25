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
  include RecordsSeriousMatches

  # How many of a country's most recent command lines the play page embeds for
  # the command field's up/down history.
  HISTORY_LIMIT = 100

  BUDGET = "budget".freeze
  # How many turns old the latest budget must be before the budget pane
  # offers Reload.
  BUDGET_RELOAD_TURNS = 5

  enum :kind, { command: 0, intercepted: 1 }, scopes: true

  belongs_to :game
  belongs_to :country
  # Deleted with the game, which has them all, rather than command by command.
  has_many :serious_matches, as: :recordable

  # No uniqueness validation: the unique index is what `CommandJournal` relies on when
  # two requests create the same row at once, and a validation would raise first.
  validates :sequence, presence: true
  validates :issued_at, presence: true
  validates :command, presence: true
  validates :output, presence: true

  # The country's most recent command lines, oldest first, for the command
  # field's history. Answers to questions are never stored here, so every row
  # is a command line. A line identical to the one before it is dropped, as
  # most shells do.
  def self.history_lines(country)
    lines = where(game_id: country.game_id, country_id: country.id)
      .order(sequence: :desc).limit(HISTORY_LIMIT).pluck(:command).reverse
    lines.chunk_while { |earlier, later| earlier == later }.map(&:first)
  end

  # The country's most recent `budget`, however it was abbreviated (Empire
  # matches a command word by prefix), or nil if they have never typed one.
  def self.latest_budget(country)
    minimum = EmpireCommands::PrefixResolver.minimum_abbreviation(BUDGET)
    words = (minimum..BUDGET.length).map { |length| BUDGET[0, length] }
    where(game_id: country.game_id, country_id: country.id)
      .where("lower(split_part(btrim(command), ' ', 1)) IN (?)", words)
      .order(sequence: :desc).first
  end

  # Whether the budget pane should offer Reload for this budget row: it is
  # BUDGET_RELOAD_TURNS or more turns behind the game, or either turn is
  # unknown, so its age can't be told.
  def self.budget_reload?(budget, game)
    return false if budget.nil?
    return true if budget.turn.nil? || game.turn.nil?

    game.turn - budget.turn >= BUDGET_RELOAD_TURNS
  end

  def self.budget?(line)
    word = line.to_s.strip.split(/\s+/).first.to_s.downcase
    word.length >= EmpireCommands::PrefixResolver.minimum_abbreviation(BUDGET) && BUDGET.start_with?(word)
  end

  def moderated_text = command
  def moderation_author_name = country&.name.to_s

  # The output as Empire printed it, one line per row, without highlighting.
  def output_text
    parsed_output.map { |line| Array(line["runs"]).map { |run| run["text"] }.join }.join("\n")
  end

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
