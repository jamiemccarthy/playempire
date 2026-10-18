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

    opened = false
    DeitySession.open(game) do |session|
      opened = true
      tables = EmpireGateway.capture_world(game: game.name, session_id: session.fetch("id"))
      WorldSnapshot.capture!(game: game, turn: game.turn, tables: tables)
      true
    end
  rescue EmpireGateway::Error => e
    detail = opened ? "#{e.class}: #{e.message}" : "could not open deity session: #{e.message}"
    Rails.logger.error("[world-snapshot] #{game.name}: #{detail}")
    false
  rescue => e
    Rails.logger.error("[world-snapshot] #{game.name}: #{e.class}: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
    false
  end
end
