# Turns a GameReference into the data an embed needs, or nil when it cannot be
# shown (AE3/AE4). A refusal is not an error: the caller keeps the reference as
# literal text, matching the "renders as text, not an error" contract.
#
# Visibility is the same rule as GameHistoryAccess, reused here rather than
# reimplemented: an embed of a finished game is public; of a running game it is
# admin-only. A non-admin who embeds a running game just sees the tag.
class GameReferenceResolver
  SECTOR_RADIUS = 3

  # Returns a payload hash for the embed, or nil if the reference cannot be
  # resolved or the viewer may not see it. `viewer` is the signed-in user or nil.
  def self.resolve(ref, viewer: nil)
    new(ref, viewer: viewer).resolve
  end

  def initialize(ref, viewer:)
    @ref = ref
    @viewer = viewer
  end

  def resolve
    game = Game.find_by(name: @ref.game_name)
    return nil if game.nil?
    return nil unless visible?(game)

    case @ref.kind
    when "sector"    then sector_payload(game)
    when "unit"      then unit_payload(game)
    when "command"   then command_payload(game)
    end
  end

  private

  def visible?(game)
    game.history_visible_to?(@viewer)
  end

  # The world window around a sector at a turn: centre coordinates, the sector
  # grid within SECTOR_RADIUS, and a cnum → country-name map. Nil when there is
  # no captured state at the turn, or a centre that lands outside the world.
  def sector_payload(game)
    turn = @ref.turn || WorldSnapshot.last_turn(game)
    state = WorldSnapshot.reconstruct(game: game, turn: turn)
    return nil if state.nil?

    sects = state["sect"] || []
    centre = sects.find { |s| s["xloc"].to_i == @ref.x && s["yloc"].to_i == @ref.y }
    return nil if centre.nil?

    owners = Array(state["nat"]).to_h { |n| [ n["cnum"].to_i, n["cname"] ] }

    {
      kind: :sector, game: game, turn: turn,
      centre: [ @ref.x, @ref.y ], owners: owners,
      grid: window_grid(sects, @ref.x, @ref.y)
    }
  end

  # The unit at a turn: the record plus cnum → country map for its owner's
  # name. Nil when the table has no such uid, or no state at the turn.
  def unit_payload(game)
    turn = @ref.turn || WorldSnapshot.last_turn(game)
    state = WorldSnapshot.reconstruct(game: game, turn: turn)
    return nil if state.nil?

    record = Array(state[@ref.unit_type]).find { |r| r["uid"].to_i == @ref.uid }
    return nil if record.nil?

    owners = Array(state["nat"]).to_h { |n| [ n["cnum"].to_i, n["cname"] ] }

    { kind: :unit, game: game, turn: turn, unit_type: @ref.unit_type, record: record, owners: owners }
  end

  # One journaled command and its decoded output. Nil when the country is not
  # in the game at that name, or it has no command at that sequence.
  def command_payload(game)
    country = game.countries.find_by(name: @ref.country_name)
    return nil if country.nil?

    command = Command.where(game: game, country: country).find_by(sequence: @ref.sequence)
    return nil if command.nil?

    { kind: :command, game: game, command: command }
  end

  # The square of sectors within SECTOR_RADIUS of (cx, cy), as rows of
  # [x, y, sector-or-nil], in the same top-to-bottom, left-to-right order the
  # map embeds render. Sectors outside the captured world are nil cells.
  def window_grid(sects, cx, cy)
    by_xy = sects.index_by { |s| [ s["xloc"].to_i, s["yloc"].to_i ] }
    (-SECTOR_RADIUS..SECTOR_RADIUS).map do |dy|
      (-SECTOR_RADIUS..SECTOR_RADIUS).map do |dx|
        x = cx + dx
        y = cy + dy
        [ x, y, by_xy[[ x, y ]] ]
      end
    end
  end
end
