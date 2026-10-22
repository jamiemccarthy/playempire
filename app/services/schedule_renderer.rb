# Renders an Empire schedule file from a GameOptions instance.
#
# The schedule file tells Empire when to run updates. The format (from
# doc/schedule in the empserver tree):
#   every N minutes   — repeating updates every N minutes
#   2007-06-01 20:00  — a single update at a specific time
#   until T           — optional limit on a repeating update
#   skip T            — skip a specific update
#
# Three shapes this renderer produces:
#   1. Start now (no starts_at): `every N minutes`, preceded by the anchor
#      (the minute the game was created) when one is given. Empire counts the
#      repeats from the last single update in the file, or, with none, from
#      the moment the server starts, so without the anchor every container
#      restart would move the update times. The anchor is already past when
#      the server reads it, so no update runs at that moment.
#   2. Daily (starts_at set): the start time as a single update, then
#      `every N minutes` for the repeating cadence.
#   3. Scheduled end (ends_at set): `every N minutes` followed by
#      `until <ends_at>`, which stops the repeating updates at that time.
#
# Shapes 2 and 3 combine: if both starts_at and ends_at are set, the output is
# the start time, then `every N minutes`, then `until <ends_at>`.
class ScheduleRenderer
  attr_reader :options

  def initialize(options, anchor: nil)
    @options = options
    @anchor = anchor
  end

  def render
    lines = []
    if options.starts_at
      lines << format_time(options.starts_at)
    elsif @anchor
      lines << format_time(@anchor)
    end

    every_line = "every #{options.update_minutes} minutes"
    every_line += " until #{format_time(options.ends_at)}" if options.ends_at
    lines << every_line

    lines.join("\n")
  end

  private

  # Empire's schedule parser accepts ISO 8601 as "YYYY-MM-DD HH:MM" (see
  # doc/schedule), not Ruby's .iso8601 which produces "YYYY-MM-DDTHH:MM:SSZ".
  def format_time(time)
    time.utc.strftime("%Y-%m-%d %H:%M")
  end
end
