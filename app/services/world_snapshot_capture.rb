# Captures a world snapshot for one game by opening a deity session, reading
# all world tables via the gateway's xdump decoder, and storing the result as
# a full or delta snapshot (see WorldSnapshot).
#
# Called by WorldSnapshotCaptureJob after each update. The service is
# idempotent per turn — the unique index on (game_id, turn) prevents duplicate
# snapshots — but the job checks for an existing snapshot before calling this
# to avoid the unnecessary gateway round trip.
class WorldSnapshotCapture
  attr_reader :game

  def initialize(game)
    @game = game
  end

  def call
    return false unless game.running?
    return false if game.turn.nil?

    session = open_deity_session
    return false if session.nil?

    begin
      tables = EmpireGateway.capture_world(game: game.name, session_id: session.fetch("id"))
      WorldSnapshot.capture!(game: game, turn: game.turn, tables: tables)
      true
    rescue EmpireGateway::Error => e
      Rails.logger.error("[world-snapshot] #{game.name}: #{e.class}: #{e.message}")
      false
    rescue => e
      Rails.logger.error("[world-snapshot] #{game.name}: #{e.class}: #{e.message}")
      Sentry.capture_exception(e) if defined?(Sentry)
      false
    ensure
      close_deity_session(session)
    end
  end

  private

  def open_deity_session
    EmpireGateway.open_session(
      game: game.name,
      country: Game::DEITY_NAME,
      password: game.deity_login_password,
      deity: true
    )
  rescue EmpireGateway::Error => e
    Rails.logger.error("[world-snapshot] #{game.name}: could not open deity session: #{e.message}")
    nil
  end

  def close_deity_session(session)
    return if session.nil?

    EmpireGateway.close_session(game: game.name, session_id: session.fetch("id"))
  rescue EmpireGateway::Error
    nil
  end
end
