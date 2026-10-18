# Things on the site that look wrong, listed first on the admin dashboard.
# Each check returns findings; nothing here changes anything.
class AdminAnomalies
  Finding = Data.define(:game, :message)

  def self.all = new.all

  def all
    unreleased_deity_locks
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
end
