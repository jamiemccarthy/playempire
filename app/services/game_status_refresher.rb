# Reads the current turn and next update time from a running game's deity
# session and writes them onto the Game row, so the games list and game page
# can show them without a round trip to Empire at render time. When the turn
# has advanced it also records when that update ran (last_update_at), because
# next_update_at always names the following update.
#
# Called periodically by GameStatusRefreshJob. The turn number comes from
# `xdump game *` (field 3 for a deity: upd_disable down turn tick rt), and the
# next update time comes from `xdump updates *` (the first record's time field,
# a Unix timestamp). Without the `*`, xdump stops to ask which records.
class GameStatusRefresher
  attr_reader :game

  def initialize(game)
    @game = game
  end

  def call
    return false unless game.running?

    opened = false
    DeitySession.open(game) do |session|
      opened = true
      refresh(session)
    end
  rescue EmpireGateway::Error => e
    detail = opened ? "#{e.class}: #{e.message}" : "could not open deity session: #{e.message}"
    Rails.logger.error("[game-status-refresh] #{game.name}: #{detail}")
    false
  rescue => e
    Rails.logger.error("[game-status-refresh] #{game.name}: #{e.class}: #{e.message}")
    false
  end

  # The same reading and writing on a deity session the caller already holds
  # (the admin schedule edit, straight after `reload`). Gateway errors are
  # the caller's to handle.
  def refresh(session)
    turn = read_turn(session)
    next_update = read_next_update(session)

    attributes = { turn: turn, next_update_at: next_update }
    # A turn that has advanced means an update ran: at the time it was
    # scheduled for, if that was known, else just now (at most a refresh
    # interval late).
    if game.turn && turn && turn > game.turn
      attributes[:last_update_at] = game.next_update_at || Time.current
    end
    previous_turn = game.turn
    previous_next_update = game.next_update_at
    game.update!(attributes)
    announce_changes(previous_turn, previous_next_update)
    true
  end

  private

  # Once a turn has been seen before, a changed turn puts a divider in every
  # country's transcript (R-91), and a changed turn or next update time swaps
  # the clock pane on every country's page (R-90). Runs after the transaction
  # commits, if there is one.
  def announce_changes(previous_turn, previous_next_update)
    return if previous_turn.nil?

    turn_changed = game.turn != previous_turn
    return unless turn_changed || game.next_update_at != previous_next_update

    names = game.countries.pluck(:name)
    playing = turn_changed ? game.countries.where.not(user_id: nil).to_a : []
    ActiveRecord.after_all_transactions_commit do
      names.each do |name|
        EmpireOutputBroadcast.clock(game: game.name, country: name)
      end
      # Each playing country reads its own `starvation` on its own session (R-100).
      playing.each { |country| StarvationReadJob.perform_later(country) }
      # The budget pane offers Reload once its budget is a few turns old (R-121).
      playing.each { |country| EmpireOutputBroadcast.budget(game: game.name, country: country.gateway_name) }
    end
  end

  def read_turn(session)
    batch = EmpireGateway.run_command(
      game: game.name,
      session_id: session.fetch("id"),
      line: "xdump game *"
    )
    lines = batch_lines(batch)
    # Deity sees: XDUMP game <ts> / upd_disable down turn tick rt / /1
    record_line = lines.find { |l| l.match?(/\A\d+\s+\d+\s+\d+\s/) }
    return nil unless record_line

    fields = record_line.split
    # upd_disable(0) down(1) turn(2) tick(3) rt(4)
    fields[2]&.to_i
  end

  def read_next_update(session)
    batch = EmpireGateway.run_command(
      game: game.name,
      session_id: session.fetch("id"),
      line: "xdump updates *"
    )
    lines = batch_lines(batch)
    # Format: XDUMP updates <ts> / <timestamp> / ... / /<count>
    # The first data line after the header is the next scheduled update.
    data_lines = lines.reject { |l| l.start_with?("XDUMP") || l.start_with?("/") }
    return nil if data_lines.empty?

    timestamp = data_lines.first.strip.to_i
    return nil if timestamp.zero?

    Time.at(timestamp).utc
  end

  def batch_lines(batch)
    return [] if batch.nil?
    (batch["lines"] || []).map { |line| (line["runs"] || []).map { |run| run["text"] }.join }
  end
end
