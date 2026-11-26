# Formats a finished game's standings for GameMailer#game_finished, as table
# rows the HTML and plain-text views share.
module GameMailerHelper
  # Each stat column, in order: the standings key and its heading.
  FINISHED_STATS = {
    sectors: "Sectors", civilians: "Civilians", military: "Military", money: "Money",
    tech: "Tech", research: "Research", education: "Education", happiness: "Happiness",
    ships: "Ships", planes: "Planes", land_units: "Land units", nukes: "Nukes"
  }.freeze

  # Shown for a stat the standings don't carry.
  MISSING_STAT = "–".freeze

  def finished_headings
    [ "Rank", "Country", "Player", *FINISHED_STATS.values ]
  end

  # One row of strings per country, in standings order. `players` maps a
  # country number to its player's display name.
  def finished_rows(standings, players)
    standings.each_with_index.map do |entry, i|
      stats = FINISHED_STATS.keys.map { |key| format_finished_stat(entry[key]) }
      [ (i + 1).to_s, entry[:name].to_s, players[entry[:number].to_i].to_s, *stats ]
    end
  end

  # A fixed-width table: rank, country and player left-aligned, stats
  # right-aligned, two spaces between columns.
  def finished_text_table(headings, rows)
    widths = headings.each_index.map { |col| ([ headings ] + rows).map { |row| row[col].length }.max }
    ([ headings ] + rows).map do |row|
      row.each_with_index.map { |cell, col| col < 3 ? cell.ljust(widths[col]) : cell.rjust(widths[col]) }.join("  ").rstrip
    end.join("\n")
  end

  def ordinal_place(rank)
    ActiveSupport::Inflector.ordinalize(rank)
  end

  private

  def format_finished_stat(value)
    case value
    when nil then MISSING_STAT
    when Float then number_with_precision(value, precision: 1)
    else number_with_delimiter(value)
    end
  end
end
