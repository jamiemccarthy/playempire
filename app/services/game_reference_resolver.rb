# Turns a GameReference into the data an embed needs, or nil when it cannot be
# shown. A refusal is not an error: the caller keeps the reference
# as literal text, matching the "renders as text, not an error" contract.
#
# Only a finished game's references resolve, whoever is looking: a forum page is
# public, and what a running game's players hold is theirs to know (D-36).
class GameReferenceResolver
  # Returns a payload hash for the embed, or nil if the reference cannot be
  # resolved.
  def self.resolve(ref) = new(ref).resolve

  # What the map shows around (x, y) in a captured world, as a WorldPicture. The
  # sector embed and its animation both use it, so they show the same window.
  def self.window(game, x, y, size, state)
    WorldPicture.new(state, around: [ x, y ], size: size, world: [ game.world_x, game.world_y ])
  end

  def initialize(ref)
    @ref = ref
  end

  # What an embed's HTML is cached under, or nil for one that isn't: a command
  # is masked for each reader, an animation may still be waiting to be drawn, and
  # neither rebuilds the world. The game's last captured turn is in it because a
  # reference can name a later turn than that, and shows the last one.
  def cache_key
    return if game.nil? || @ref.turn_to

    last_turn = WorldSnapshot.last_turn(game)
    target = case @ref.kind
    when "sector" then [ @ref.x, @ref.y, @ref.size ]
    when "unit"   then [ @ref.unit_type, @ref.uid ]
    end
    [ game.id, last_turn, @ref.turn || last_turn, @ref.kind, *target ] if target
  end

  def resolve
    return nil if game.nil?

    case @ref.kind
    when "sector"    then @ref.turn_to ? animation_payload(game) : sector_payload(game)
    when "unit"      then unit_payload(game)
    when "command"   then command_payload(game)
    end
  end

  private

  # The game, if it is finished.
  def game
    return @game if defined?(@game)

    found = Game.find_by(name: @ref.game_name)
    @game = (found if found&.finished?)
  end

  # The world window around a sector at a turn. Nil when there is no captured
  # state at the turn, or a centre that lands outside the world.
  def sector_payload(game)
    turn = @ref.turn || WorldSnapshot.last_turn(game)
    picture = picture_at(game, turn)
    return nil if picture.nil?

    { kind: :sector, game: game, turn: turn, centre: [ @ref.x, @ref.y ], size: @ref.size, picture: picture }
  end

  # The window around the reference's sector at a turn. Nil when nothing was
  # captured by then, or the world has no such sector.
  def picture_at(game, turn)
    state = WorldSnapshot.reconstruct(game: game, turn: turn)
    return nil if state.nil?

    picture = self.class.window(game, @ref.x, @ref.y, @ref.size, state)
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
  # by its first turn, the world has no such sector, or it would be a new `Slice`
  # in a game that has Slice::MOST_PER_GAME. An existing one has passed those
  # checks, so the world isn't rebuilt to make them again. Drawing never blocks
  # the request.
  def animation_payload(game)
    turn_from = @ref.turn
    turn_to = [ @ref.turn_to, turn_from + Slice::MAX_TURNS - 1, WorldSnapshot.last_turn(game).to_i ].min
    return nil if turn_from > turn_to

    window = { centre_x: @ref.x, centre_y: @ref.y, size: @ref.size, turn_from: turn_from, turn_to: turn_to }
    slice = game.slices.find_by(window)
    if slice.nil?
      return nil if game.slices.count >= Slice::MOST_PER_GAME || picture_at(game, turn_from).nil?

      slice = Slice.for(game: game, **window)
    end
    SliceRenderJob.perform_later(slice) unless slice.drawn?

    { kind: :animation, game: game, slice: slice }
  end
end
