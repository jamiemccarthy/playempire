# Evaluates whether a game should end, and finishes it when it should.
#
# Empire has no built-in win conditions (checked against the 4.4.1 source:
# no victory, draw, or timeout logic anywhere in src/). So Rails owns this
# entirely. The ending rule is chosen when the game is created and stored on
# the game; this service applies that rule (D-30).
#
# The three rules:
#   * scheduled       — the game's schedule has a `until T` and T has passed.
#   * last_standing   — one country is the only one still holding sectors.
#   * admin_declared  — only an admin or the game's creator finishes the
#                       game, through #declare, which works under any rule.
#
# The service is called every minute from GameEvaluationJob, which matches any
# game's update pace (D-31). It reads the world through the
# same decoded deity read snapshot capture uses (EmpireGateway.capture_world),
# so the passwd field is stripped in the gateway and never reaches Rails
# (D-13). The standings it records are FinalStandings, built from that read,
# or from the latest saved world snapshot when the read fails (D-82).
# Game#finish! queues stopping the container (D-30); its volumes are kept
# until an admin destroys the game.
class GameEnder
  attr_reader :game, :log

  def initialize(game)
    @game = game
    @log = []
  end

  # Check whether this game's ending condition has been met, and finish it if
  # so. Returns true if the game was finished, false if it is still running.
  def call
    return false unless game.running?

    case game.ending_rule
    when "scheduled"
      check_scheduled
    when "last_standing"
      check_last_standing
    else
      # No rule, or admin_declared, which is handled manually.
      false
    end
  end

  # An ending by an admin (D-30) or by the game's creator (D-85): the reason
  # they gave, standings read the same way as the evaluator's, and who it
  # was. Works whatever the ending rule. A pending game has no world to read,
  # so it finishes with no standings.
  def declare(reason:, by:)
    raise ArgumentError, "#{game.name} is not pending or running" unless game.running? || game.pending?

    game.finish!(reason: reason, standings: game.running? ? final_standings : nil, by: by)
    note "declared finished by user #{by.id}: #{reason}"
    true
  end

  private

  # The schedule's `until T` is stored as ends_at when the game is created
  # (GameOptions). Once it has passed the game finishes, even if neither the
  # world nor a snapshot can be read for standings.
  def check_scheduled
    ends_at = game.ends_at
    return false if ends_at.nil? || Time.current < ends_at

    finish("Scheduled end reached at #{ends_at.iso8601}", final_standings)
  end

  # A country is out once it holds no sectors. Never fires on a game that
  # started with one country: the rule is for a multiplayer game reduced to
  # one survivor.
  #
  # Sectors change hands only between updates, so the world is read once per
  # turn: ending_checked_turn records the turn last read, and is written only
  # after a successful read, so a failed read is retried on the next call.
  # Only a live read can end the game; a snapshot may be a turn behind.
  def check_last_standing
    return false if game.countries.count <= 1
    return false if game.turn.nil? || game.ending_checked_turn == game.turn

    tables = read_world
    # A read missing either table would look like a world nobody holds.
    return false if tables.nil? || tables["sect"].nil? || tables["nat"].nil?

    game.update!(ending_checked_turn: game.turn)

    standings = FinalStandings.from_tables(tables)
    holders = standings.select { |entry| entry[:sectors].positive? }
    return false if holders.size > 1

    reason = if holders.any?
      "Last country standing: #{holders.first[:name].presence || "country #{holders.first[:number]}"} is the only one holding sectors"
    else
      "No countries hold any sectors"
    end
    finish(reason, standings)
  end

  def finish(reason, standings)
    game.finish!(reason: reason, standings: standings)
    note reason
    true
  end

  # The standings to record at the finish: from a live read of the world, or
  # from the latest saved snapshot when that fails; nil when neither exists.
  def final_standings
    tables = read_world || last_snapshot
    tables && FinalStandings.from_tables(tables)
  end

  def last_snapshot
    turn = WorldSnapshot.last_turn(game)
    return nil if turn.nil?

    note "standings from the snapshot of turn #{turn}"
    WorldSnapshot.reconstruct(game: game, turn: turn)
  end

  # The decoded world tables, or nil when the deity session can't be opened
  # or the read fails.
  def read_world
    opened = false
    DeitySession.open(game) do |session|
      opened = true
      EmpireGateway.capture_world(game: game.name, session_id: session.fetch("id"))
    end
  rescue EmpireGateway::Error => e
    note(opened ? "could not read the world: #{e.message}" : "could not open deity session: #{e.message}")
    nil
  end

  def note(message)
    @log << message
    Rails.logger.info("[game-ender] #{game.name}: #{message}")
  end
end
