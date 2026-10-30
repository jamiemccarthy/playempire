# Headlines from NewsHeadlines, as list items.
module NewsHelper
  # Hovering shows when the headline happened, in the viewer's own time zone
  # (local_time_controller.js); the UTC title stands until that runs. One
  # repeated over a stretch shows its first and latest times.
  def news_headline_item(headline)
    repeated = headline.last_at != headline.first_at
    title = news_utc(headline.first_at)
    title += " to #{news_utc(headline.last_at)}" if repeated

    tag.li(headline.text, title: title,
                          data: { controller: "local-time", local_time_format_value: "title",
                                  local_time_datetime_value: headline.first_at.utc.iso8601,
                                  local_time_until_value: (headline.last_at.utc.iso8601 if repeated) })
  end

  private

  def news_utc(time) = time.utc.strftime("%Y-%m-%d %H:%M UTC")
end
