module ApplicationHelper
  # "2026-09-26T00:51:47Z (about 14 hours ago)" — the absolute UTC timestamp
  # plus Rails' own relative phrase (relative_time_in_words), so the precision
  # and wording stay the framework's. Note Rails renders the hour band as
  # "about N hours ago".
  def human_timestamp(time)
    return "" if time.nil?

    "#{time.utc.iso8601} (#{relative_time_in_words(time)})"
  end
end
