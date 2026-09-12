# Turns a booted Empire container into a game this app can hand out.
#
# The container builds its own world on first start — `files -f` then
# `fairland` — and deliberately stops there, because the next step is where
# passwords enter the picture and nothing secret may be baked into an image.
# This is that next step, run once per game:
#
#   1. Replace the deity password. Empire compiles in "peter" for country 0,
#      so every server in the world starts out with the same one.
#   2. Create one country per capital fairland chose, each with a password
#      generated here, and place its capital.
#   3. Log in as each country to confirm the password Postgres holds is the
#      one the server will accept.
#
# It runs from a job, never from a request: it is dozens of round trips to a
# container, and nobody is waiting on the result in a browser.
#
# Everything is written to Postgres before it is sent to Empire. If the two
# disagree afterwards, the recovery is to destroy the volume and set the game
# up again — a game whose countries nobody has claimed has nothing in it worth
# saving, so there is no reconciliation logic here and there should not be.
class GameSetup
  class Error < StandardError; end

  # Empire prints nothing when `add` succeeds, so an argument prompt coming
  # back means it stopped to ask a question, and every question it asks at that
  # point is a refusal in disguise ("Are you sure?" when the number is taken).
  class Interrupted < Error; end

  attr_reader :game, :log

  def initialize(game)
    @game = game
    @log = []
  end

  def call
    raise Error, "#{game.name} has already been set up" if game.set_up?

    open_deity_session
    rotate_deity_password
    create_countries
    verify_countries
    finalize_status
    game
  ensure
    close_deity_session
  end

  private

  def open_deity_session
    session = EmpireGateway.open_session(
      game: game.name,
      country: Game::DEITY_NAME,
      password: game.deity_login_password,
      deity: true
    )
    @deity_session_id = session.fetch("id")
    note "opened the deity session"
  end

  def close_deity_session
    return if @deity_session_id.nil?

    EmpireGateway.close_session(game: game.name, session_id: @deity_session_id)
    @deity_session_id = nil
  rescue EmpireGateway::Error
    # Setup's result does not depend on the goodbye landing.
    nil
  end

  # A game with a future starts_at stays pending — its schedule file holds
  # back updates until that time. GameStartJob, scheduled for starts_at,
  # converts reservations to claims and flips the status to running.
  # GameReminderJob sends the reminder email reminder_offset_minutes before.
  # A game with no starts_at (or one already in the past) goes running now.
  def finalize_status
    game.update!(set_up_at: Time.current)

    if game.starts_at && game.starts_at > Time.current
      GameStartJob.set(wait_until: game.starts_at).perform_later(game)
      schedule_reminder(game)
      note "game is pending, starts at #{game.starts_at.iso8601}"
    else
      game.update!(status: "running")
      note "game is running"
    end
  end

  def schedule_reminder(game)
    reminder_time = game.reminder_time
    return if reminder_time.nil? || reminder_time <= Time.current

    GameReminderJob.set(wait_until: reminder_time).perform_later(game)
  end

  # Stored before it is sent, so that a reply lost in transit leaves Postgres
  # holding the password the server accepted rather than the one it replaced.
  def rotate_deity_password
    return note "deity password already replaced" if game.deity_password.present?

    game.update!(deity_password: Country.generate_empire_password)
    deity("edit c 0 r #{game.deity_password}")
    note "replaced the deity password"
  end

  def create_countries
    capitals.each do |capital|
      number = capital.fetch("number")
      if game.countries.exists?(number: number)
        note "country #{number} was already created"
        next
      end

      country = game.countries.create!(
        number: number,
        name: Country.placeholder_name(number),
        capital_x: capital.fetch("x"),
        capital_y: capital.fetch("y")
      )
      deity("add #{number} #{country.name} #{country.empire_password} p")
      deity("newcap #{number} #{country.capital_x},#{country.capital_y}")
      note "created country #{number} (#{country.name}) at #{country.capital_x},#{country.capital_y}"
    end
  end

  # The gateway reads fairland's newcap_script, which is the only record of
  # where each capital belongs — the coordinates are chosen while the
  # continents are grown and are never written into the game data.
  def capitals
    found = EmpireGateway.capitals(game: game.name)
    raise Error, "the gateway has no capital plan for #{game.name}" if found.empty?

    found
  end

  # The real check that setup worked: the server accepts the password this app
  # believes in. A country that cannot log in is worse than one that does not
  # exist, because nothing else in the app can tell the difference.
  def verify_countries
    game.countries.order(:number).each do |country|
      session = EmpireGateway.open_session(
        game: game.name, country: country.gateway_name, password: country.empire_password
      )
      EmpireGateway.close_session(game: game.name, session_id: session.fetch("id"))
      note "verified country #{country.number}"
    rescue EmpireGateway::Error => e
      raise Error, "country #{country.number} (#{country.name}) cannot log in: #{e.message}"
    end
  end

  # Run one deity command and insist it finished. `discarded` means the gateway
  # threw the output away rather than hand back a password, which is expected
  # for a country `edit` and is not a failure.
  def deity(line)
    batch = EmpireGateway.run_command(
      game: game.name, session_id: @deity_session_id, line: line
    )
    prompt = batch["prompt"] || {}
    return batch if prompt["type"] == "command"

    raise Interrupted, "#{redact(line)} stopped to ask: #{prompt['text']}"
  end

  # Commands are logged so an operator can see what setup did. Two of them
  # carry a password on the command line, so the log gets the shape rather
  # than the line.
  def redact(line)
    line.sub(/\A(\s*(?:add\s+\d+\s+\S+|ed(?:i(?:t)?)?\s+c\S*\s+\d+\s+r)\s+)\S+/i, '\1<password>')
  end

  def note(message)
    @log << message
    Rails.logger.info("[game-setup] #{game.name}: #{message}")
  end
end
