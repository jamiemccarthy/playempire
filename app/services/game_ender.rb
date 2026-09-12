# Evaluates whether a game should end, and finishes it when it should.
#
# Empire has no built-in win conditions (checked against the 4.4.1 source:
# no victory, draw, or timeout logic anywhere in src/). So Rails owns this
# entirely. The ending rule is chosen when the game is created and stored on
# the game; this service reads the deity session and applies that rule.
#
# The three rules:
#   * scheduled       — the game's schedule has a `until T` and T has passed.
#   * last_standing   — one country is the only one still holding sectors.
#   * admin_declared  — an admin has called finish; this service is not
#                       involved in that path.
#
# The service is called from a periodic job. It opens a deity session, reads
# the nation table, and checks the rule. It never stops the container — that
# is a separate admin action, and the data is kept until the admin destroys it.
class GameEnder
  class Error < StandardError; end

  attr_reader :game, :log

  def initialize(game)
    @game = game
    @log = []
  end

  # Check whether this game's ending condition has been met, and finish it if
  # so. Returns true if the game was finished, false if it is still running.
  def call
    return false unless game.running?
    return false if game.ending_rule.nil?

    case game.ending_rule
    when "scheduled"
      check_scheduled
    when "last_standing"
      check_last_standing
    else
      # admin_declared is handled manually, not by this evaluator.
      false
    end
  end

  private

  def check_scheduled
    # The schedule's `until T` is stored as ends_at on the game (set by Phase S
    # when the game is created). When that time has passed, the game is
    # finished and the standings at that moment are the result.
    ends_at = game.ends_at if game.respond_to?(:ends_at, true)
    return false if ends_at.nil?
    return false if Time.current < ends_at

    standings = capture_standings
    game.finish!(
      reason: "Scheduled end reached at #{ends_at.iso8601}",
      standings: standings
    )
    note "finished by scheduled end at #{ends_at.iso8601}"
    true
  end

  def check_last_standing
    # Don't fire on a game that started with one country — a solo game is
    # still a game. The rule is for when a multiplayer game has reduced to
    # one survivor, not for a game that was never multiplayer.
    return false if game.countries.count <= 1

    nations = read_nations
    return false if nations.nil?

    # A country is eliminated when it holds zero sectors. The nation table's
    # stat field (nation-status) tells us this: "active" countries hold
    # sectors, "sanctuary" countries have not started yet, and a country that
    # has lost all its sectors is still in the nation table but holds nothing.
    # The most reliable signal is the xcap/ycap being -1,-1 (capital lost) and
    # no sectors — but the nation table does not carry a sector count. So we
    # read xdump sect and count per country.
    sector_counts = count_sectors_per_country(nations)
    active = sector_counts.reject { |_, count| count.zero? }

    if active.size <= 1
      winner = active.keys.first
      standings = capture_standings
      reason = if winner
                 "Last country standing: country #{winner} is the only one holding sectors"
      else
                 "No countries hold any sectors"
      end
      game.finish!(reason: reason, standings: standings)
      note reason
      true
    else
      false
    end
  end

  # Read the nation table from the deity session. The gateway decoder strips
  # the passwd column from xdump nat output, so the password never reaches
  # this method. This ad-hoc parser extracts only the fields needed for
  # standings; a future pass can switch to the gateway's decoder entirely.
  def read_nations
    session = open_deity_session
    return nil if session.nil?

    begin
      # Use the synchronous command API to read the nation table.
      batch = EmpireGateway.run_command(
        game: game.name,
        session_id: session.fetch("id"),
        line: "xdump nat *"
      )

      nations = parse_nations(batch)
      note "read #{nations.size} countries from the nation table"
      nations
    rescue EmpireGateway::Error => e
      note "could not read nation table: #{e.message}"
      nil
    ensure
      close_deity_session(session)
    end
  end

  def count_sectors_per_country(nations)
    session = open_deity_session
    return {} if session.nil?

    begin
      batch = EmpireGateway.run_command(
        game: game.name,
        session_id: session.fetch("id"),
        line: "xdump sect *"
      )

      # Count sectors per country. Each sector record's first field is the
      # owning country number.
      counts = Hash.new(0)
      parse_sectors(batch).each do |sector|
        cnum = sector[:owner]
        counts[cnum] += 1 if cnum && cnum > 0
      end

      nations.transform_values { |_info| counts[_info[:number]] || 0 }
    rescue EmpireGateway::Error => e
      note "could not read sector table: #{e.message}"
      {}
    ensure
      close_deity_session(session)
    end
  end

  # Parse the raw xdump nat output into an array of hashes, stripping the
  # password column. The nation table's fields (from xdump meta nat):
  # cnum, stat, flags, cname, passwd, ip, userid, xcap, ycap, xorg, yorg,
  # update, tgms, ann, timeused, btu, access, milreserve, money, login,
  # logout, newstim, annotim, tech, research, education, happiness.
  def parse_nations(batch)
    lines = batch_lines(batch)
    return [] if lines.empty?

    # The field names come from the xdump meta; we only need a few.
    # The passwd field (index 4) is stripped here.
    nations = []
    lines.each do |line|
      next unless line.start_with?("XDUMP")

      # Data lines are space-separated, with strings quoted.
      # We only need cnum, cname, and the stat for the standings.
      fields = parse_xdump_line(line)
      next unless fields && fields.size >= 5

      nations << {
        number: fields[0].to_i,
        name: fields[3].to_s.delete_prefix('"').delete_suffix('"'),
        stat: fields[1].to_s.delete_prefix('"').delete_suffix('"')
      }
    end

    nations
  end

  def parse_sectors(batch)
    lines = batch_lines(batch)
    sectors = []
    lines.each do |line|
      next unless line.start_with?("XDUMP")

      fields = parse_xdump_line(line)
      next unless fields && fields.size >= 2

      sectors << { owner: fields[0].to_i }
    end
    sectors
  end

  # A simple xdump line parser: splits on spaces, respecting quoted strings.
  def parse_xdump_line(line)
    line.scan(/(?:"[^"]*"|\S+)/).map { |token| token.delete_prefix('"').delete_suffix('"') }
  rescue StandardError
    nil
  end

  def batch_lines(batch)
    return [] if batch.nil?
    (batch["lines"] || []).map { |line| (line["runs"] || []).map { |run| run["text"] }.join }
  end

  def capture_standings
    # The standings are a snapshot of each country's position at the moment
    # of finishing. The nation table gives us the essentials.
    nations = read_nations
    return nil if nations.nil?

    nations.map do |nation|
      {
        number: nation[:number],
        name: nation[:name],
        status: nation[:stat]
      }
    end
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
