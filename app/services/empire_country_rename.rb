# Renames a country on the Empire server and confirms the new name can log
# in, through a deity session opened for the purpose. Shared by CountryClaim
# (a country's first name) and CountryRename (the one free rename
# afterward) — both need the exact same server-then-row ordering: nothing is
# written to Postgres until the server has accepted the name.
#
# Going through the deity's `edit` rather than the player's own `change` is
# what makes this free. A player's own `change` is intercepted by the gateway
# entirely (see the `empire-server` skill), and issuing it for real would cost
# BTUs and money — a cost this app does not yet charge or track.
class EmpireCountryRename
  class Rejected < StandardError; end

  # Empire prints this when it rejects an `edit`, with the reason on the line
  # before ("Country #0 is already called `POGO'"). Checked against 4.4.1,
  # which is the version this deployment pins.
  USAGE_LINE = /\AUsage: edit /

  def self.call(...) = new(...).call

  def initialize(game:, country:, name:)
    @game = game
    @country = country
    @name = name
  end

  def call
    DeitySession.open(@game, wait: DeitySession::PAGE_WAIT) do |session|
      @deity_session_id = session.fetch("id")
      rename
      confirm_login
    end
  end

  private

  def rename
    batch = EmpireGateway.run_command(
      game: @game.name, session_id: @deity_session_id,
      # Quoted so a name with a space arrives as one argument (NameFormat).
      line: %(edit c #{@country.number} n "#{@name}")
    )
    lines = plain_lines(batch)
    return unless lines.any? { |line| line.match?(USAGE_LINE) }

    raise Rejected, rejection_reason(lines)
  end

  # The check that matters: the server accepts the name this app is about to
  # write down. `rename` reads what Empire said, which catches the failures
  # Empire announces; this catches the rest.
  def confirm_login
    session = EmpireGateway.open_session(
      game: @game.name, country: @name, password: @country.empire_password
    )
    EmpireGateway.close_session(game: @game.name, session_id: session.fetch("id"))
  rescue EmpireGateway::Error => e
    raise Rejected, "The server would not accept that name: #{e.message}"
  end

  # Everything Empire printed before its usage line is the reason it refused.
  def rejection_reason(lines)
    reason = lines.take_while { |line| !line.match?(USAGE_LINE) }.join(" ").strip
    reason.presence || "The server would not accept that name."
  end

  def plain_lines(batch)
    Array(batch["lines"]).map do |line|
      Array(line["runs"]).map { |run| run["text"] }.join
    end
  end
end
