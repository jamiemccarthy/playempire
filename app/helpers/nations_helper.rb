module NationsHelper
  # (label, key, formatter) — the order the summary card renders in.
  NATION_STATS = [
    [ "Money", "money", :nation_number ],
    [ "Tech", "tech", :nation_decimal ],
    [ "Research", "research", :nation_decimal ],
    [ "Education", "education", :nation_decimal ],
    [ "Happiness", "happiness", :nation_decimal ],
    [ "BTUs", "btu", :nation_number ],
    [ "Military reserve", "milreserve", :nation_number ],
    [ "Last login", "login", :nation_timestamp ]
  ].freeze

  def nation_stats(country)
    NATION_STATS.map { |label, key, formatter| [ label, send(formatter, country[key]) ] }
  end

  def nation_number(value) = number_with_delimiter(value)
  def nation_decimal(value) = number_with_precision(value, precision: 1)

  def nation_timestamp(value)
    return "never" if value.to_i.zero?

    Time.at(value).to_fs(:long)
  end

  # A unit's own name if it was given one, else just its type — Empire lets
  # `name` be blank, and a table row with an empty cell reads as broken
  # rather than as "unnamed".
  def unit_label(unit)
    unit["name"].presence || unit["type_name"]
  end

  # The unit kinds the map draws as markers (R-97); nukes stay in the table only.
  MAPPED_UNIT_KINDS = %w[ships planes land].freeze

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
