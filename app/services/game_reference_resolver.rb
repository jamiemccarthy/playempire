# Turns a GameReference into the data an embed needs, or nil when it cannot be
# shown (AE3/AE4/AE5). A refusal is not an error: the caller keeps the reference
# as literal text, matching the "renders as text, not an error" contract.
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

  # The reconstructed world at `turn`, windowed to a square within
  # SECTOR_RADIUS of (cx, cy), with its owner map. Shared by the static sector
  # embed and the animated slice renderer (AE4/AE5) so one windowing
  # implementation feeds both. Returns nil when the turn has no captured state.
  #
  # Result: { state, sects, owners, grid } where `sects` is the full captured
  # sect table, `owners` maps cnum → country name, and `grid` is rows of
  # [x, y, sector-or-nil] in rendering order.
  def self.window_state(game, cx, cy, turn)
    state = WorldSnapshot.reconstruct(game: game, turn: turn)
    return nil if state.nil?

    sects = state["sect"] || []
    owners = Array(state["nat"]).to_h { |n| [ n["cnum"].to_i, n["cname"] ] }

    { state: state, sects: sects, owners: owners, grid: window_grid(sects, cx, cy) }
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
    when "slice"     then slice_payload(game)
    end
  end

  private

  def visible?(game)
    game.history_visible_to?(@viewer)
  end

  # The world window around a sector at a turn: centre coordinates, a cnum →
  # country map, and the grid. Nil when there is no captured state at the turn,
  # or a centre that lands outside the world.
  def sector_payload(game)
    turn = @ref.turn || WorldSnapshot.last_turn(game)
    window = self.class.window_state(game, @ref.x, @ref.y, turn)
    return nil if window.nil?

    centre = window[:sects].find { |s| s["xloc"].to_i == @ref.x && s["yloc"].to_i == @ref.y }
    return nil if centre.nil?

    {
      kind: :sector, game: game, turn: turn,
      centre: [ @ref.x, @ref.y ], owners: window[:owners], grid: window[:grid]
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

  # The animated slice: the cached `Slice` record for this window and turn
  # range, found or created, with its render job enqueued when the GIF is not
  # attached yet. Nil when the range is malformed or no snapshot exists at the
  # first turn (nothing to animate). The render never blocks the request path.
  def slice_payload(game)
    turn_from = @ref.turn
    turn_to = @ref.turn_to
    return nil if turn_from.nil? || turn_to.nil? || turn_from > turn_to

    # A slice needs a captured state at its first turn to be meaningful.
    return nil if WorldSnapshot.reconstruct(game: game, turn: turn_from).nil?

    slice = Slice.for(
      game: game,
      centre_x: @ref.x, centre_y: @ref.y,
      turn_from: turn_from, turn_to: turn_to
    )
    SliceRenderJob.perform_later(slice) unless slice.file.attached?

    { kind: :slice, game: game, slice: slice }
  end
  private_class_method def self.window_grid(sects, cx, cy)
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
