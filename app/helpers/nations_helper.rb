module NationsHelper
  # (label, key, formatter) — the order the summary card renders in.
  NATION_STATS = [
    [ "Money", "money", :nation_number ],
    [ "Tech", "tech", :nation_decimal ],
    [ "Research", "research", :nation_decimal ],
    [ "Education", "education", :nation_decimal ],
    [ "Happiness", "happiness", :nation_decimal ],
    [ "Military reserve", "milreserve", :nation_number ],
    [ "Last login", "login", :nation_timestamp ]
  ].freeze

  def nation_stats(country)
    NATION_STATS.map { |label, key, formatter| [ label, send(formatter, country[key]) ] }
  end

  def nation_number(value) = number_with_delimiter(value)
  def nation_decimal(value) = number_with_precision(value, precision: 1)

  # AP-style month abbreviations. local_time_controller.js carries the same list.
  AP_MONTHS = %w[Jan. Feb. March April May June July Aug. Sept. Oct. Nov. Dec.].freeze

  # How long ago a moment was, for the sidebar: "just now", "3 minutes ago",
  # "1 hour ago", up to and including 36 hours; beyond that "Oct. 21 14:51"
  # (UTC here; the browser re-renders it in the viewer's zone). The same rules
  # live in local_time_controller.js, which keeps the text current on an open page.
  def friendly_time(time, now: Time.current)
    seconds = (now - time).to_i
    minutes = seconds / 60
    hours = minutes / 60

    if seconds < 60 then "just now"
    elsif minutes < 60 then pluralize(minutes, "minute") + " ago"
    elsif seconds <= 36 * 3600 then pluralize(hours, "hour") + " ago"
    else
      utc = time.utc
      "#{AP_MONTHS[utc.month - 1]} #{utc.day} #{utc.strftime('%H:%M')}"
    end
  end

  # The last-login time as a <time> element: the exact moment in `datetime`
  # and `title`, friendly text inside, and the local-time controller
  # re-rendering it in the viewer's zone as the minutes pass.
  def nation_timestamp(value)
    return "never" if value.to_i.zero?

    time = Time.at(value).utc
    tag.time(friendly_time(time), datetime: time.iso8601, title: time.strftime("%Y-%m-%d %H:%M:%S UTC"),
             data: { controller: "local-time", local_time_format_value: "friendly" })
  end

  # A unit's own name if it was given one, else just its type — Empire lets
  # `name` be blank, and a table row with an empty cell reads as broken
  # rather than as "unnamed".
  def unit_label(unit)
    unit["name"].presence || unit_type_label(unit)
  end

  # A unit's type name, or its type number when the gateway could not name it:
  # Empire lists only the types the country's tech reaches, and a country can
  # own a unit above that (R-18).
  def unit_type_label(unit)
    unit["type_name"] || "unknown type #{unit['type']}"
  end

  # The column holding a unit's group letter, for the kinds whose table shows
  # a number and a group (R-127): fleet, wing or army. Nil for nukes.
  UNIT_GROUP_COLUMNS = { "ships" => "fleet", "planes" => "wing", "land" => "army" }.freeze

  def unit_group_column(kind) = UNIT_GROUP_COLUMNS[kind]

  # A column heading that sorts its unit table (sortable_table_controller.js):
  # `key` names the `data-sort-<key>` attribute each row's cell carries, and
  # `kind` is "number" or "text".
  def unit_sort_heading(label, key, kind)
    tag.th(aria: { sort: "none" }) do
      tag.button(label, type: "button", class: "pe-nation__sort",
                        data: { action: "sortable-table#sort", sortable_table_key_param: key,
                                sortable_table_kind_param: kind })
    end
  end

  # A unit's location as text that sorts by row, then column, the way the
  # sector table sorts coordinates. The offset keeps negative coordinates in
  # order as text.
  def unit_location_sort_value(unit)
    format("%06d,%06d", unit["yloc"].to_i + 100_000, unit["xloc"].to_i + 100_000)
  end

  # The unit kinds the map draws as markers (R-97); nukes stay in the table only.
  MAPPED_UNIT_KINDS = %w[ships planes land].freeze

  # Whether a unit's type is military, read from the type's own flags (and a
  # ship's firing range) as the gateway passes them on, so a game with a
  # changed unit configuration is judged by what its types can do rather than
  # by their names (R-97). Economic is everything else. A unit whose type the
  # gateway could not read (nil flags, R-18) counts as military.
  MILITARY_SHIP_FLAGS = %w[torp dchrg plane miss mine sweep sub-torp land anti-missile].freeze
  MILITARY_PLANE_FLAGS = %w[tactical bomber intercept escort missile cargo para].freeze
  ECONOMIC_LAND_FLAGS = %w[supply radar].freeze

  def unit_military?(kind, unit)
    flags = unit.fetch("type_flags")
    return true if flags.nil?

    case kind
    when "ships" then unit.fetch("type_frnge").positive? || flags.intersect?(MILITARY_SHIP_FLAGS)
    when "planes" then flags.intersect?(MILITARY_PLANE_FLAGS)
    when "land" then !flags.intersect?(ECONOMIC_LAND_FLAGS)
    else false
    end
  end

  # The data a unit's table row carries for its kind's map marker
  # (map_interaction_controller.js, drawUnits): where it is and what to call
  # it, and for a kind the map draws, whether its type is military and how
  # efficient it is. A ship's row also says what the map needs to find the
  # flagship of a typed `navigate` (R-130): its number and fleet, whether it
  # has a crew, and whether its type may sail through a canal.
  def unit_row_data(kind, unit)
    data = { unit_kind: kind, unit_x: unit["xloc"], unit_y: unit["yloc"], unit_label: unit_label(unit) }
    return data unless MAPPED_UNIT_KINDS.include?(kind)

    data.merge!(unit_military: unit_military?(kind, unit), unit_effic: unit["effic"])
    return data unless kind == "ships"

    data.merge(unit_uid: unit["uid"], unit_fleet: unit["fleet"].to_s,
               unit_crewed: unit["civil"].to_i.positive? || unit["milit"].to_i.positive?,
               unit_canal: Array(unit["type_flags"]).include?("canal"))
  end

  # A unit's location as a button that points the map at it: the same
  # data-coordinate attributes a transcript coordinate carries (so the map
  # scrolls to and selects the sector), plus the unit kind so the map can
  # highlight that kind's marker. Plain text for a kind the map doesn't draw.
  def unit_location_link(kind, unit)
    text = "#{unit['xloc']},#{unit['yloc']}"
    return text unless MAPPED_UNIT_KINDS.include?(kind)

    tag.button(text, type: "button", class: "pe-transcript__coord",
                     data: { coordinate_x: unit["xloc"], coordinate_y: unit["yloc"], unit_link: kind })
  end
end
