module ApplicationHelper
  # Text a player typed, as this reader sees it (D-41): serious words are always
  # masked, and replaceable ones unless the reader has switched that off. For
  # every place that shows one person's words to another.
  def mask_for_reader(text) = Masking.mask(text, mask_words: mask_words?)

  def mask_words? = current_user ? current_user.mask_language? : true

  # The time in the viewer's zone (local_time_tag) plus Rails' own relative
  # phrase (relative_time_in_words), so the wording stays the framework's:
  # "Sep 26, 2026, 1:51 AM EDT (about 14 hours ago)". Rails renders the hour
  # band as "about N hours ago".
  def human_timestamp(time)
    return "" if time.nil?

    safe_join([ local_time_tag(time), " (#{relative_time_in_words(time)})" ])
  end

  # A game's hours of play (PlayHours), "13:00 to 03:00 UTC", which the
  # `local-hours` Stimulus controller rewrites into the viewer's own zone.
  def play_hours_tag(play_hours)
    utc = [ play_hours.opens, play_hours.closes ].map { |hour| format("%02d:00", hour) }
    tag.span("#{utc.first} to #{utc.last} UTC",
             data: { controller: "local-hours", local_hours_opens_value: play_hours.opens,
                     local_hours_closes_value: play_hours.closes })
  end

  # When a closed game next opens, "13:00 UTC", which the play page's
  # `play-hours` Stimulus controller rewrites into the viewer's own zone.
  def next_opening_tag(play_hours)
    opening = play_hours.next_opening(Time.current)
    tag.time(opening.strftime("%H:%M UTC"), datetime: opening.iso8601, data: { play_hours_target: "opening" })
  end

  # A time shown as UTC text that the `local-time` Stimulus controller
  # rewrites into the viewer's own zone; without JavaScript the UTC text stays.
  # format: :time shows only the time of day, to the second.
  def local_time_tag(time, format: nil)
    if format == :time
      tag.time(time.utc.strftime("%H:%M:%S UTC"), datetime: time.utc.iso8601,
               data: { controller: "local-time", local_time_format_value: "time" })
    else
      tag.time(time.utc.strftime("%Y-%m-%d %H:%M UTC"),
               datetime: time.utc.iso8601, data: { controller: "local-time" })
    end
  end
end
