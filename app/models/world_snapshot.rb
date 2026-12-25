require "zlib"
require "stringio"
require "json"

# A snapshot of a game's world state at one turn, captured via `xdump` on a
# deity session after each update. Full snapshots store every row of every
# world table; delta snapshots store only the rows that changed since the
# previous snapshot. A reader reconstructs the state at any captured turn by
# starting from the nearest full and applying deltas forward.
#
# The world tables captured are: sect, nat, ship, plane, land, nuke.
# Characteristic tables (sect-chr, ship-chr, etc.) are static configuration
# that does not change between updates, so they are not snapshot.
#
# The gateway decoder strips the `passwd` field from `nat` records before they
# leave the gateway process, so passwords never reach this model. A spec
# proves that invariant.
class WorldSnapshot < ApplicationRecord
  FULL_INTERVAL = 10
  # How many snapshots `each_state` holds in memory at once.
  BATCH_SIZE = 50

  TABLES = %w[sect nat ship plane land nuke].freeze

  PRIMARY_KEYS = {
    "sect" => %w[xloc yloc],
    "nat"  => %w[cnum],
    "ship" => %w[uid],
    "plane" => %w[uid],
    "land" => %w[uid],
    "nuke" => %w[uid]
  }.freeze

  enum :kind, { full: 0, delta: 1 }, scopes: true

  belongs_to :game

  validates :turn, presence: true, uniqueness: { scope: :game_id }
  validates :captured_at, presence: true
  validates :data, presence: true

  # Store a snapshot for `turn`. `tables` is a hash of table name to an array
  # of record hashes (string keys, as they arrive from the gateway's JSON
  # response). Decides full versus delta automatically: the first snapshot for
  # a game is always full, and one in every FULL_INTERVAL is full thereafter.
  def self.capture!(game:, turn:, tables:)
    kind = determine_kind(game)

    data = if kind == :full
      tables
    else
      previous = last_turn(game)
      if previous
        prev_state = reconstruct(game: game, turn: previous)
        if prev_state
          diff(prev_state, tables)
        else
          # Previous state could not be reconstructed — fall back to full.
          kind = :full
          tables
        end
      else
        kind = :full
        tables
      end
    end

    create!(
      game: game,
      turn: turn,
      captured_at: Time.current,
      kind: kind,
      data: gzip(JSON.generate(data))
    )
  end

  # Reconstruct the full world state at `turn` by starting from the nearest
  # full snapshot at or before `turn` and applying deltas forward. Returns a
  # hash of table name to an array of record hashes, or nil if no full
  # snapshot exists at or before `turn`.
  def self.reconstruct(game:, turn:)
    base = where(game: game, kind: :full).where("turn <= ?", turn).order(turn: :desc).first
    return nil if base.nil?

    state = base.apply_to({})
    where(game: game, kind: :delta)
      .where(turn: (base.turn + 1)..turn)
      .order(:turn)
      .each { |delta| state = delta.apply_to(state) }

    state.transform_values(&:values)
  end

  # Yields every snapshot of the game in turn order, or only those in a range of
  # turns, each with the full world state at its turn, as `reconstruct` returns
  # it. Reads each snapshot once, so it is the way to go through many turns.
  def self.each_state(game:, turns: nil)
    snapshots = where(game: game)
    if turns
      base = snapshots.full.where(turn: ..turns.first).maximum(:turn)
      snapshots = snapshots.where(turn: (base || turns.first)..turns.last)
    end

    state = nil
    snapshots.find_each(cursor: [ :turn, :id ], batch_size: BATCH_SIZE) do |snapshot|
      next if state.nil? && snapshot.delta?

      state = snapshot.apply_to(state || {})
      yield snapshot, state.transform_values(&:values) if turns.nil? || turns.cover?(snapshot.turn)
    end
  end

  # The turn of the most recent snapshot for this game, or nil if none.
  def self.last_turn(game)
    where(game: game).maximum(:turn)
  end

  # The world after this snapshot, given the one before it: table name → key →
  # record. A full snapshot replaces the world and a delta changes it in place.
  def apply_to(state)
    return parsed_data.to_h { |table, records| [ table, self.class.index_by_key(table, records) ] } if full?

    parsed_data.each do |table, changes|
      records = (state[table] ||= {})
      changes.each { |key, record| record.nil? ? records.delete(key) : records[key] = record }
    end
    state
  end

  def parsed_data
    JSON.parse(self.class.gunzip(data))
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

  # ── Private ──

  def self.determine_kind(game)
    last_full = where(game: game, kind: :full).order(turn: :desc).first
    return :full if last_full.nil?

    count_since_full = where(game: game).where("turn > ?", last_full.turn).count
    count_since_full >= FULL_INTERVAL - 1 ? :full : :delta
  end
  private_class_method :determine_kind

  # Compute the delta between `previous_state` and `current_state`. Both are
  # hashes of table name to array of record hashes. The result is a hash of
  # table name to a hash of `key → record` (changed/new) or `key → nil`
  # (deleted). Tables with no changes are omitted.
  def self.diff(previous_state, current_state)
    result = {}

    TABLES.each do |table|
      prev = index_by_key(table, previous_state[table] || [])
      curr = index_by_key(table, current_state[table] || [])
      changes = {}

      curr.each do |key, record|
        changes[key] = record if prev[key] != record
      end

      prev.each do |key, _|
        changes[key] = nil unless curr.key?(key)
      end

      result[table] = changes unless changes.empty?
    end

    result
  end
  private_class_method :diff

  def self.index_by_key(table, records)
    key_fields = PRIMARY_KEYS.fetch(table)
    records.to_h do |record|
      key = key_fields.map { |field| record[field] }.join(",")
      [ key, record ]
    end
  end
end
