module ApplicationHelper
  # "2026-09-26T00:51:47Z (about 14 hours ago)" — the absolute UTC timestamp
  # plus Rails' own relative phrase (relative_time_in_words), so the precision
  # and wording stay the framework's. Note Rails renders the hour band as
  # "about N hours ago".
  def human_timestamp(time)
    return "" if time.nil?

    "#{time.utc.iso8601} (#{relative_time_in_words(time)})"
  end

  # The Empire commands this player can see, as names — the vocabulary the
  # command line's Tab autocomplete completes against. Visibility is the same
  # permit-bit rule the help pane and CommandHelpController apply (a country
  # that never broke sanctuary is limited to the sanctuary subset).
  def command_names_for(country)
    broke = country.broke_sanctuary?
    EmpireCommands::PrefixResolver
      .visible_commands(deity: false, sanctuary: !broke, active: !!broke)
      .map(&:name)
  end

  # A time shown as UTC text that the `local-time` Stimulus controller
  # rewrites into the viewer's own zone; without JavaScript the UTC text stays.
  def local_time_tag(time)
    tag.time(time.utc.strftime("%Y-%m-%d %H:%M UTC"),
             datetime: time.utc.iso8601, data: { controller: "local-time" })
  end
end
