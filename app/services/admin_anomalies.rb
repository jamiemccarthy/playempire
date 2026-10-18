# Things on the site that look wrong, listed first on the admin dashboard.
# Each check returns findings; nothing here changes anything. A finding about
# the whole site rather than one game has no game.
class AdminAnomalies
  Finding = Data.define(:game, :message)

  # [T] How far past next_update_at a running game may be before it counts
  # as stopped. The status refresh moves next_update_at on once an update runs.
  UPDATE_GRACE = 5.minutes
  # [T] How many update intervals may pass with no update, or no backup in R2.
  STALLED_INTERVALS = 3
  # [T] The shortest wait for a backup: archives reach R2 on BackupUploadJob's
  # 10-minute cycle, however often the game updates.
  BACKUP_MINIMUM_WAIT = 30.minutes
  # [T] The interval assumed for a game that doesn't record its own.
  DEFAULT_UPDATE_INTERVAL = 1.day

  def self.all = new.all

  def all
    unreachable_services + container_drift + unreleased_deity_locks + stopped_turns + stale_backups
  end

  private

  def container_manager = @container_manager ||= ContainerManager.new

  def availability = @availability ||= container_manager.availability

  # Each check is bounded (ContainerManager::AVAILABILITY_TIMEOUT,
  # EmpireGateway::UP_READ_TIMEOUT), so a hung service slows the page by
  # seconds rather than hanging it.
  def unreachable_services
    findings = []
    consequence = "so no game can be created, and no game container checked, started or backed up"
    case availability
    when :service_unreachable
      findings << Finding.new(game: nil, message: "the game-containers service is unreachable, #{consequence}")
    when :docker_unreachable
      findings << Finding.new(game: nil, message: "the game-containers service can't reach Docker, #{consequence}")
    end
    findings << Finding.new(game: nil, message: "the gateway is unreachable, so nobody can play") unless EmpireGateway.up?
    findings
  end

  # Game rows and containers that don't match (GameReconciler): a container
  # whose game is gone, a game whose container is gone, or a container that is
  # running when its game says it shouldn't be, or the reverse. Only checked
  # when the service and Docker answer; an unreachable one is already a
  # finding above.
  def container_drift
    return [] unless availability == :available

    drift = GameReconciler.new(container_lister: container_manager).call
    games = Game.where(id: drift.filter_map(&:game_id)).index_by(&:id)
    drift.map do |entry|
      case entry.kind
      when :orphaned_container
        Finding.new(game: nil, message: "a game container (#{entry.container_id}) is left over from a game that no longer exists")
      when :missing_container
        Finding.new(game: games[entry.game_id], message: "its container is gone")
      else
        game = games[entry.game_id]
        Finding.new(game: game, message: "is #{game&.status} but its container is #{entry.container_status}")
      end
    end
  rescue ContainerManager::Error => e
    [ Finding.new(game: nil, message: "game containers couldn't be listed: #{e.message}") ]
  end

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

  # R2BackupUploader stamps backup_uploaded_at after each upload. A running
  # game that hasn't had one for several update intervals (or since it was set
  # up) has no recent copy of its world off the VM.
  def stale_backups
    Game.where(status: "running").order(:name).filter_map do |game|
      interval = game.update_minutes&.minutes || DEFAULT_UPDATE_INTERVAL
      wait = [ interval * STALLED_INTERVALS, BACKUP_MINIMUM_WAIT ].max
      since = game.backup_uploaded_at || game.set_up_at || game.created_at
      next if since > wait.ago

      message = if game.backup_uploaded_at
        "no backup reached R2 since #{game.backup_uploaded_at.utc.iso8601}"
      else
        "no backup has reached R2"
      end
      Finding.new(game: game, message: message)
    end
  end
end
