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
#   1. Blitz (no starts_at): just `every N minutes` — updates start immediately.
#   2. Daily (starts_at set): the start time as a single update, then
#      `every N minutes` for the repeating cadence.
#   3. Scheduled end (ends_at set): `every N minutes` followed by
#      `until <ends_at>`, which stops the repeating updates at that time.
#
# Shapes 2 and 3 combine: if both starts_at and ends_at are set, the output is
# the start time, then `every N minutes`, then `until <ends_at>`.
class ScheduleRenderer
  attr_reader :options

  def initialize(options)
    @options = options
  end

  def render
    lines = []
    lines << options.starts_at.iso8601 if options.starts_at
    lines << "every #{options.update_minutes} minutes"
    lines << "until #{options.ends_at.iso8601}" if options.ends_at
    lines.join("\n")
  end
end
