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
end
