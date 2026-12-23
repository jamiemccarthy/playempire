# The part of each day a game is open (D-91): when its updates run and its
# players can give commands. `opens` and `closes` are whole hours UTC, 0 to 23,
# and the game is open from the first up to, not including, the second. The
# same hour for both means around the clock.
#
# The hours are fixed in UTC, so they don't move with daylight saving time.
class PlayHours
  HOURS = 0..23
  MINUTES_PER_DAY = 24 * 60

  attr_reader :opens, :closes

  def initialize(opens: 0, closes: 0)
    @opens = opens
    @closes = closes
  end

  def around_the_clock? = opens == closes

  # How long the game is open each day.
  def minutes = around_the_clock? ? MINUTES_PER_DAY : (closes - opens) % 24 * 60

  def closed_minutes = MINUTES_PER_DAY - minutes

  def open_at?(time)
    utc = time.utc
    (utc.hour * 60 + utc.min - opens * 60) % MINUTES_PER_DAY < minutes
  end

  # The next time after `time` that the game opens.
  def next_opening(time) = next_at(opens * 60, time)

  # The first time after `after` of each of the day's updates, soonest first.
  # They count back from closing time, so one always runs as the game closes
  # and none as it opens: open 9:00 to 13:00 with an update every 60 minutes,
  # they run at 10:00, 11:00, 12:00 and 13:00.
  def update_times(every_minutes:, after:)
    (0...minutes).step(every_minutes).map { |before_closing| next_at(closes * 60 - before_closing, after) }.sort
  end

  private

  def next_at(minute_of_day, time)
    at = time.utc.beginning_of_day + (minute_of_day % MINUTES_PER_DAY).minutes
    at > time ? at : at + 1.day
  end
end
