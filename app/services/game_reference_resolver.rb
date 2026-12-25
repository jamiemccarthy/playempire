# Turns a GameReference into the data an embed needs, or nil when it cannot be
# shown. A refusal is not an error: the caller keeps the reference
# as literal text, matching the "renders as text, not an error" contract.
#
# Visibility is the same rule as GameHistoryAccess, reused here rather than
# reimplemented: an embed of a finished game is public; of a running game it is
# admin-only. A non-admin who embeds a running game just sees the tag.
class GameReferenceResolver
  # Returns a payload hash for the embed, or nil if the reference cannot be
  # resolved or the viewer may not see it. `viewer` is the signed-in user or nil.
  def self.resolve(ref, viewer: nil)
    new(ref, viewer: viewer).resolve
  end

  # What the map shows around (x, y) in a captured world, as a WorldPicture. The
  # sector embed and its animation both use it, so they show the same window.
  def self.window(game, x, y, state)
    WorldPicture.new(state, around: [ x, y ], world: [ game.world_x, game.world_y ])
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
    when "sector"    then @ref.turn_to ? animation_payload(game) : sector_payload(game)
    when "unit"      then unit_payload(game)
    when "command"   then command_payload(game)
    end
  end

  private

  def visible?(game)
    game.history_visible_to?(@viewer)
  end

  # The world window around a sector at a turn. Nil when there is no captured
  # state at the turn, or a centre that lands outside the world.
  def sector_payload(game)
    turn = @ref.turn || WorldSnapshot.last_turn(game)
    picture = picture_at(game, turn)
    return nil if picture.nil?

    { kind: :sector, game: game, turn: turn, centre: [ @ref.x, @ref.y ], picture: picture }
  end

  # The window around the reference's sector at a turn. Nil when nothing was
  # captured by then, or the world has no such sector.
  def picture_at(game, turn)
    state = WorldSnapshot.reconstruct(game: game, turn: turn)
    return nil if state.nil?

    picture = self.class.window(game, @ref.x, @ref.y, state)
    picture if picture.sectors.any? { |sector| sector.x == @ref.x && sector.y == @ref.y }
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

  # The window animated over a range of turns: its `Slice`, found or created,
  # with the job that draws it enqueued if it hasn't been drawn. The range ends
  # after Slice::MAX_TURNS turns or at the game's last captured one, however far
  # the reference asks. Nil when it ends before it begins, nothing was captured
  # by its first turn, or the world has no such sector. An existing `Slice` has
  # passed those checks, so the world isn't rebuilt to make them again. Drawing
  # never blocks the request.
  def animation_payload(game)
    turn_from = @ref.turn
    turn_to = [ @ref.turn_to, turn_from + Slice::MAX_TURNS - 1, WorldSnapshot.last_turn(game).to_i ].min
    return nil if turn_from > turn_to

    window = { centre_x: @ref.x, centre_y: @ref.y, turn_from: turn_from, turn_to: turn_to }
    slice = game.slices.find_by(window)
    return nil if slice.nil? && picture_at(game, turn_from).nil?

    slice ||= Slice.for(game: game, **window)
    SliceRenderJob.perform_later(slice) unless slice.drawn?

    { kind: :animation, game: game, slice: slice }
  end
end
