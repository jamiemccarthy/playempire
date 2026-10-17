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
#   * admin_declared  — only an admin finishes the game, through #declare,
#                       which works under any rule.
#
# The service is called every minute from GameEvaluationJob, which matches any
# game's update pace (D-31). It reads the world through the
# same decoded deity read snapshot capture uses (EmpireGateway.capture_world),
# so the passwd field is stripped in the gateway and never reaches Rails
# (D-13). It never stops the container — that is a separate admin action, and
# the data is kept until the admin destroys it.
class GameEnder
  # Nation-table statuses that are not a country in play: empty slots and the
  # deity.
  NOT_PLAYING = %w[unused deity].freeze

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

  # An admin's ending (D-30): the reason they gave, standings read the same
  # way as the evaluator's (nil when the world can't be read, as for a
  # scheduled end), and which admin it was. Works whatever the ending rule.
  def declare(reason:, by:)
    raise ArgumentError, "#{game.name} is not running" unless game.running?

    tables = read_world
    game.finish!(reason: reason, standings: tables && standings(tables), by: by)
    note "declared finished by user #{by.id}: #{reason}"
    true
  end

  private

  # The schedule's `until T` is stored as ends_at when the game is created
  # (GameOptions). Once it has passed the game finishes, even if the world
  # can't be read for standings; the finished page falls back to the final
  # snapshot then.
  def check_scheduled
    ends_at = game.ends_at
    return false if ends_at.nil? || Time.current < ends_at

    tables = read_world
    finish("Scheduled end reached at #{ends_at.iso8601}", tables && standings(tables))
  end

  # A country is out once it holds no sectors. Never fires on a game that
  # started with one country: the rule is for a multiplayer game reduced to
  # one survivor.
  #
  # Sectors change hands only between updates, so the world is read once per
  # turn: ending_checked_turn records the turn last read, and is written only
  # after a successful read, so a failed read is retried on the next call.
  def check_last_standing
    return false if game.countries.count <= 1
    return false if game.turn.nil? || game.ending_checked_turn == game.turn

    tables = read_world
    return false if tables.nil?

    game.update!(ending_checked_turn: game.turn)

    holders = sector_counts(tables).keys
    return false if holders.size > 1

    reason = if holders.any?
      "Last country standing: country #{holders.first} is the only one holding sectors"
    else
      "No countries hold any sectors"
    end
    finish(reason, standings(tables))
  end

  def finish(reason, standings)
    game.finish!(reason: reason, standings: standings)
    note reason
    true
  end

  # Each country in play with its sector count, most sectors first: the same
  # shape GamesHelper#ranked_standings builds from the final snapshot (D-33).
  def standings(tables)
    counts = sector_counts(tables)
    tables.fetch("nat")
      .reject { |nat| NOT_PLAYING.include?(nat["stat"]) }
      .map { |nat| { number: nat["cnum"], name: nat["cname"], sectors: counts[nat["cnum"]] } }
      .sort_by { |entry| [ -entry[:sectors], entry[:number] ] }
  end

  # Sectors held, keyed by owning country number. Unowned sectors (owner 0)
  # are left out, so the keys are exactly the countries still holding land.
  def sector_counts(tables)
    tables.fetch("sect").each_with_object(Hash.new(0)) do |sect, counts|
      owner = sect["owner"].to_i
      counts[owner] += 1 if owner.positive?
    end
  end

  # The decoded world tables, or nil when the deity session can't be opened
  # or the read fails.
  def read_world
    session = open_deity_session
    return nil if session.nil?

    EmpireGateway.capture_world(game: game.name, session_id: session.fetch("id"))
  rescue EmpireGateway::Error => e
    note "could not read the world: #{e.message}"
    nil
  ensure
    close_deity_session(session)
  end

  def open_deity_session
    EmpireGateway.open_session(
      game: game.name,
      country: Game::DEITY_NAME,
      password: game.deity_login_password,
      deity: true
    )
  rescue EmpireGateway::Error => e
    note "could not open deity session: #{e.message}"
    nil
  end

  def close_deity_session(session)
    return if session.nil?

    EmpireGateway.close_session(game: game.name, session_id: session.fetch("id"))
  rescue EmpireGateway::Error
    nil
  end

  def note(message)
    @log << message
    Rails.logger.info("[game-ender] #{game.name}: #{message}")
  end
end
