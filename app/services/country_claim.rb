# Hands one of a game's unclaimed countries to a player, under a name they
# chose.
#
# Two things have to agree afterwards, and the whole design of this class is
# about making sure they do. Empire looks a country up by an exact string
# compare on its name (`natbyname`, src/lib/player/nat.c:39) and has no path
# that takes a number, so the name in the `countries` row is the credential the
# gateway logs in with. A row that says "Freedonia" while the server still says
# "Country3" is a country nobody can play.
#
# So the server is changed first and the row second:
#
#   1. Take the lowest-numbered unclaimed country and lock its row.
#   2. Check the name on this side, rename the country on the server, and
#      confirm by logging in under the new name.
#   3. Only then write the player and the name.
#
# Nothing is written until every one of those has passed, so a failure anywhere
# leaves the country unclaimed and nobody is left owning a country they cannot
# log into. The drift that is possible runs the other way — the rename lands
# and the write does not — and it is harmless: nothing logs into an unclaimed
# country, and the next claim renames it again.
#
# The transaction is here for the row lock rather than for rollback. A lock
# lives only as long as its transaction, and without one two players arriving
# together would both pick the same country, the second write silently taking
# it from the first.
class CountryClaim
  class Error < StandardError; end

  # Every country in the game already belongs to someone.
  class NoCountryLeft < Error; end

  # Empire would not take the name. Its own reason is in the message.
  class NameRejected < Error; end

  # Empire prints this when it rejects an `edit`, with the reason on the line
  # before ("Country #0 is already called `POGO'"). Checked against 4.4.1,
  # which is the version this deployment pins.
  USAGE_LINE = /\AUsage: edit /

  attr_reader :game, :user, :name

  def initialize(game:, user:, name:)
    @game = game
    @user = user
    @name = name.to_s.strip
  end

  def call
    raise Error, "#{game.name} is not ready to be played yet." unless game.set_up?
    raise Error, "You already have a country in #{game.name}." if game.country_for(user)

    open_deity_session
    claim
  ensure
    close_deity_session
  end

  private

  # The session is opened outside the transaction so that only the rename and
  # the check are inside it, rather than three round trips and a login.
  def claim
    Country.transaction do
      country = next_unclaimed
      country.assign_attributes(user: user, name: name, claimed_at: Time.current)
      # Length, format, and both uniqueness rules are checked here rather than
      # after the rename, so an ordinary bad name costs no round trip and
      # cannot leave the server renamed for a row that will not save.
      raise NameRejected, country.errors.full_messages.to_sentence unless country.valid?

      rename(country)
      confirm_login(country)
      country.save!
      country
    end
  end

  # `SKIP LOCKED` rather than a plain `FOR UPDATE`: two players claiming at once
  # should take two different countries. A plain lock would make the second wait
  # on the first and then, because Postgres re-checks the row after acquiring the
  # lock, come back empty rather than moving on to the next country.
  def next_unclaimed
    country = game.countries.unclaimed.order(:number).lock("FOR UPDATE SKIP LOCKED").first
    raise NoCountryLeft, "Every country in #{game.name} has been taken." if country.nil?

    country
  end

  def rename(country)
    batch = EmpireGateway.run_command(
      game: game.name, session_id: @deity_session_id,
      line: "edit c #{country.number} n #{name}"
    )
    lines = plain_lines(batch)
    return unless lines.any? { |line| line.match?(USAGE_LINE) }

    raise NameRejected, rejection_reason(lines)
  end

  # The check that matters: the server accepts the name this app is about to
  # write down. `rename` reads what Empire said, which catches the failures
  # Empire announces; this catches the rest.
  def confirm_login(country)
    session = EmpireGateway.open_session(
      game: game.name, country: name, password: country.empire_password
    )
    EmpireGateway.close_session(game: game.name, session_id: session.fetch("id"))
  rescue EmpireGateway::Error => e
    raise NameRejected, "The server would not accept that name: #{e.message}"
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

  def open_deity_session
    session = EmpireGateway.open_session(
      game: game.name, country: Game::DEITY_NAME,
      password: game.deity_login_password, deity: true
    )
    @deity_session_id = session.fetch("id")
  end

  def close_deity_session
    return if @deity_session_id.nil?

    EmpireGateway.close_session(game: game.name, session_id: @deity_session_id)
    @deity_session_id = nil
  rescue EmpireGateway::Error
    # The claim's result does not depend on the goodbye landing.
    nil
  end
end
