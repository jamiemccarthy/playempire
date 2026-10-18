# Things on the site that look wrong, listed first on the admin dashboard.
# Each check returns findings; nothing here changes anything.
class AdminAnomalies
  Finding = Data.define(:game, :message)

  # [T] How far past next_update_at a running game may be before it counts
  # as stopped. The status refresh moves next_update_at on once an update runs.
  UPDATE_GRACE = 5.minutes
  # [T] How many update intervals may pass with no update.
  STALLED_INTERVALS = 3

  def self.all = new.all

  def all
    unreleased_deity_locks + stopped_turns
  end

  private

  # Releasing the deity lock sets deity_locked_until back to nil (D-9), so a
  # time in the past means a holder stopped without releasing it. Others can
  # take the lock again by now; the finding is that something died mid-use.
  def unreleased_deity_locks
    Game.where(deity_locked_until: ...Time.current).order(:name).map do |game|
      Finding.new(game: game,
                  message: "deity session lock was never released (held until #{game.deity_locked_until.utc.iso8601})")
    end
  end

  # A running game whose next update is overdue, or whose last update is
  # several intervals old, has stopped: the container is down, the schedule is
  # wrong, or Empire skipped updates because the pre-update hook failed.
  def stopped_turns
    Game.where(status: "running").order(:name).filter_map do |game|
      if game.next_update_at && game.next_update_at < UPDATE_GRACE.ago
        Finding.new(game: game, message: "update due at #{game.next_update_at.utc.iso8601} hasn't happened")
      elsif game.update_minutes && game.last_update_at &&
            game.last_update_at < (game.update_minutes * STALLED_INTERVALS).minutes.ago
        Finding.new(game: game, message: "no update since #{game.last_update_at.utc.iso8601}, " \
                                         "though it updates every #{game.update_minutes} minutes")
      end
    end
  end
end
