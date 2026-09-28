# Composes the two halves of a game's history — the world snapshots and the
# command journal — into "the world at a point in time", for replaying a
# finished game (Phase AC).
#
# The world is captured exactly once per update, at each turn. A command's
# effect first shows up in the snapshot of the turn after it ran, never the
# moment it ran, so the reader does what the capture makes possible and no
# more: it returns the exact world state at the last captured turn at or
# before the target time, together with every journaled command issued since
# that snapshot captured — the record of what happened between the state and
# the target. It does not attempt sub-turn reconstruction, which would need
# per-command world deltas the capture does not store (the ROADMAP's note that
# a replay shows what happened, not what would have happened).
class WorldReader
  # The world and the commands that followed it, as of `at`. Returns nil when
  # the game has no snapshot captured at or before `at`.
  #
  # Result: { turn:, captured_at:, state:, commands: } where `state` is the
  # reconstructed world hash (table name → records, as WorldSnapshot#reconstruct
  # returns) and `commands` is the journaled commands issued after that
  # snapshot, oldest first.
  def self.state_at(game:, at: Time.current)
    snapshot = WorldSnapshot.where(game: game)
                            .where("captured_at <= ?", at)
                            .order(:turn)
                            .last
    return nil if snapshot.nil?

    state = WorldSnapshot.reconstruct(game: game, turn: snapshot.turn)
    return nil if state.nil?

    commands = Command.where(game: game)
                      .includes(:country)
                      .where("issued_at > ?", snapshot.captured_at)
                      .where("issued_at <= ?", at)
                      .order(:issued_at, :sequence)

    {
      turn: snapshot.turn,
      captured_at: snapshot.captured_at,
      state: state,
      commands: commands.map { |command| command_view(command) }
    }
  end

  # The world state at one captured turn and the commands that ran during it.
  # `turn` names a snapshot's turn; the state is that snapshot reconstructed,
  # and the commands are those stamped with that turn at ingest. Returns nil
  # when the game has no snapshot for that turn.
  #
  # Result shape matches .state_at: { turn:, captured_at:, state:, commands: }.
  def self.at_turn(game:, turn:)
    snapshot = WorldSnapshot.find_by(game: game, turn: turn)
    return nil if snapshot.nil?

    state = WorldSnapshot.reconstruct(game: game, turn: turn)
    return nil if state.nil?

    commands = Command.where(game: game, turn: turn)
                      .includes(:country)
                      .order(:issued_at, :sequence)

    {
      turn: turn,
      captured_at: snapshot.captured_at,
      state: state,
      commands: commands.map { |command| command_view(command) }
    }
  end

  def self.command_view(command)
    {
      sequence: command.sequence,
      country: command.country&.name,
      turn: command.turn,
      kind: command.kind,
      command: command.command,
      issued_at: command.issued_at,
      output: command.parsed_output
    }
  end
  private_class_method :command_view
end
