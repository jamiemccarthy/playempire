# The standings recorded when a game finishes: each country in play with what
# it held on the final turn, most sectors first (D-33, D-82).
#
# Reads the decoded world tables, as the gateway's /world read or
# WorldSnapshot.reconstruct returns them: a hash of table name to an array of
# records with string keys. A table missing from the hash counts as empty.
class FinalStandings
  # Nation-table statuses that are not a country in play: empty slots and the
  # deity.
  NOT_PLAYING = %w[unused deity].freeze

  # Tables whose rows carry soldiers in `milit`, all counted as military.
  MILITARY_TABLES = %w[sect ship land].freeze

  # Unit tables counted per owner, and the standings key each count goes in.
  UNIT_COUNTS = { "ship" => :ships, "plane" => :planes, "land" => :land_units, "nuke" => :nukes }.freeze

  def self.from_tables(tables)
    new(tables).entries
  end

  def initialize(tables)
    @tables = tables
  end

  def entries
    sectors = tally("sect") { 1 }
    civilians = tally("sect") { |sect| sect["civil"].to_i }
    military = MILITARY_TABLES.map { |table| tally(table) { |row| row["milit"].to_i } }
    units = UNIT_COUNTS.to_h { |table, key| [ key, tally(table) { 1 } ] }

    rows("nat")
      .reject { |nat| NOT_PLAYING.include?(nat["stat"]) }
      .map do |nat|
        number = nat["cnum"].to_i
        entry = {
          number: number,
          name: nat["cname"],
          sectors: sectors[number],
          civilians: civilians[number],
          military: military.sum { |counts| counts[number] },
          money: nat["money"].to_i,
          tech: nat["tech"].to_f.round(2),
          research: nat["research"].to_f.round(2),
          education: nat["education"].to_f.round(2),
          happiness: nat["happiness"].to_f.round(2)
        }
        units.each { |key, counts| entry[key] = counts[number] }
        entry
      end
      .sort_by { |entry| [ -entry[:sectors], entry[:number] ] }
  end

  private

  def rows(table)
    Array(@tables[table])
  end

  # Sums the block's value per owning country. Rows owned by nobody (owner 0)
  # are left out.
  def tally(table)
    rows(table).each_with_object(Hash.new(0)) do |row, totals|
      owner = row["owner"].to_i
      totals[owner] += yield(row) if owner.positive?
    end
  end
end
