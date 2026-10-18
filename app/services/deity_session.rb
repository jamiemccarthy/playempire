# One user of a game's deity session at a time (D-9, R-71).
#
# The gateway hands every caller that opens (game, deity) the same session, so
# two callers at once would share it and the first to finish would close it
# under the other. Every caller goes through `DeitySession.open`, which takes a
# per-game lock row on `games` before opening and releases it after closing.
#
# The lock is two columns written by single conditional UPDATEs, not a
# Postgres advisory lock: production reaches the database through a pooler in
# transaction mode, where a session-level advisory lock can be released on a
# different backend than took it. `deity_locked_until` bounds how long a
# crashed holder can block the game; release sets it back to nil, so a value
# in the past means a holder never released (the admin page lists those).
class DeitySession
  # Raised when the lock is still held after waiting. A kind of gateway error,
  # so callers that already degrade on an unreachable gateway degrade on this.
  class Busy < EmpireGateway::Error; end

  # [T] How long a holder may keep the lock before others may take it.
  HOLD = 5.minutes
  # [T] How long a job waits for the lock before giving up until its next run.
  WAIT = 30.seconds
  # [T] How long a page waits; a person is looking at it.
  PAGE_WAIT = 5.seconds
  POLL_INTERVAL = 0.25

  # Takes the lock, opens the deity session, yields the gateway's session hash
  # (its "id" is what other EmpireGateway calls take), then closes the session
  # and releases the lock, whatever the block does.
  def self.open(game, hold: HOLD, wait: WAIT)
    token = acquire(game, hold: hold, wait: wait)
    begin
      session = EmpireGateway.open_session(
        game: game.name,
        country: Game::DEITY_NAME,
        password: game.deity_login_password,
        deity: true
      )
      yield session
    ensure
      close(game, session) if session
      release(game, token)
    end
  end

  def self.acquire(game, hold:, wait:)
    token = SecureRandom.hex(16)
    deadline = Time.current + wait
    loop do
      now = Time.current
      taken = Game.where(id: game.id)
                  .where("deity_locked_until IS NULL OR deity_locked_until < ?", now)
                  .update_all(deity_locked_until: now + hold, deity_lock_token: token)
      return token if taken == 1
      raise Busy, "#{game.name}'s deity session is in use; try again shortly" if Time.current >= deadline

      sleep POLL_INTERVAL
    end
  end

  def self.release(game, token)
    Game.where(id: game.id, deity_lock_token: token).update_all(deity_locked_until: nil, deity_lock_token: nil)
  end

  def self.close(game, session)
    EmpireGateway.close_session(game: game.name, session_id: session.fetch("id"))
  rescue EmpireGateway::Error
    # The lock is released either way. A session the gateway kept open is
    # the one it returns to the next holder's open.
    nil
  end
  private_class_method :acquire, :release, :close
end
