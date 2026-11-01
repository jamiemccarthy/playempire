# The play page's first-session checklist (R-104): the opening moves from the
# how-to-play-empire skill, each ticked from what the site has stored for this
# country. Most steps tick once the country's own journal of typed commands
# (`commands` rows) shows the command; the sector table step ticks once the
# player has scrolled the map pane down to it (`sector_table_viewed_at`), and
# the move step only once civilians went into a sector the player designated.
# It never contacts Empire. Nothing here runs a command; a step's button
# prefills the command field and the player sends it (D-57).
class FirstSessionChecklist
  # `command` is the Empire command a step's button prefills, or nil for a step
  # the player does on the page rather than by typing.
  Step = Data.define(:name, :command, :explanation)

  SECTOR_TABLE = "sector table".freeze

  STEPS = [
    Step.new("break", "break", "Leave sanctuary and place your capital."),
    Step.new(SECTOR_TABLE, nil, "Scroll the map pane down to the table of your sectors, below the map."),
    Step.new("explore", "explore", "Move civilians into nearby empty land to claim it. They'll work it once you designate it."),
    Step.new("designate", "designate", "Set what a sector you own is for, such as a mine."),
    Step.new("move", "move", "Move more civilians from a capital into a sector you designated. The more people work a sector, the faster it builds up."),
    Step.new("budget", "budget", "See what the next update will earn and spend, in the Budget pane.")
  ].freeze

  # Empire's direction letters and the coordinate step each one takes
  # (`diroff` in the server's src/lib/global/dir.c). `h`, `v` and `m` stop,
  # view or draw a map without moving, so they aren't here.
  DIRECTIONS = {
    "u" => [ 1, -1 ], "j" => [ 2, 0 ], "n" => [ 1, 1 ],
    "b" => [ -1, 1 ], "g" => [ -2, 0 ], "y" => [ -1, -1 ]
  }.freeze

  COORDINATE = /\A(-?\d+),(-?\d+)\z/
  # One side of a sector area: a number or a range, `2` or `0:4`.
  RANGE = /(-?\d+)(?::(-?\d+))?/
  AREA = /\A#{RANGE},#{RANGE}\z/
  PATH = /\A[yugjbnhvm]+\z/

  # Empire prints this only once a move has gone through (`move.c`).
  MOVED = /mob left in /

  def initialize(country)
    @country = country
  end

  # The steps, each paired with whether the country has done it.
  def steps
    done = done_names
    STEPS.map { |step| [ step, done.include?(step.name) ] }
  end

  def complete?
    done_names.size == STEPS.size
  end

  def dismissed?
    @country.checklist_dismissed_at.present?
  end

  # The pane renders only while there is something left to do and the player
  # has not dismissed it.
  def visible?
    !dismissed? && !complete?
  end

  # Whether the play page should watch for the player scrolling to the sector
  # table: only while the checklist shows and that step is still open.
  def watching_sector_table?
    visible? && @country.sector_table_viewed_at.nil?
  end

  private

  def done_names
    @done_names ||= STEPS.select { |step| done?(step) }.map(&:name)
  end

  def done?(step)
    case step.name
    when SECTOR_TABLE then @country.sector_table_viewed_at.present?
    when "move" then civilians_moved_into_designated_sector?
    else rows.any? { |row| typed?(row.command, step.command) }
    end
  end

  # The country's commands, oldest first: the command line only, since the
  # output is needed just for moves.
  def rows
    @rows ||= Command.where(game_id: @country.game_id, country_id: @country.id)
      .order(:sequence).select(:id, :sequence, :command).to_a
  end

  # Empire matches a command word by prefix, so "des" counts as "designate"
  # once it is long enough for Empire to resolve it to that command.
  def typed?(line, command)
    word = line.to_s.strip.split(/\s+/).first.to_s.downcase
    minimum = EmpireCommands::PrefixResolver.minimum_abbreviation(command) || command.length
    word.length >= minimum && command.start_with?(word)
  end

  # A `move` of civilians, typed with its destination or path, that went
  # through, into a sector named by an earlier `designate` as one coordinate or
  # a rectangle. A path answered at Empire's prompt isn't journaled, and a
  # designation by radius, realm or selector isn't read, so those don't tick.
  def civilians_moved_into_designated_sector?
    designated = []
    rows.each do |row|
      words = row.command.to_s.strip.split(/\s+/)
      if typed?(row.command, "designate")
        area = parse_area(words[1])
        designated << area if area && words[2]
      elsif typed?(row.command, "move") && words[1].to_s.downcase.start_with?("c")
        destination = move_destination(words[2], words[4])
        next unless destination && designated.any? { |area| covers?(area, destination) }
        return true if Command.find(row.id).output_text.match?(MOVED)
      end
    end
    false
  end

  # Where a move from `from` ends, given a destination coordinate or a path.
  def move_destination(from, to)
    start = from.to_s.match(COORDINATE)
    return unless start && to

    if (finish = to.match(COORDINATE))
      [ finish[1].to_i, finish[2].to_i ]
    elsif to.downcase.match?(PATH)
      to.downcase.each_char.reduce([ start[1].to_i, start[2].to_i ]) do |(x, y), letter|
        dx, dy = DIRECTIONS.fetch(letter, [ 0, 0 ])
        [ x + dx, y + dy ]
      end
    end
  end

  # A sector area as an x range and a y range.
  def parse_area(text)
    match = text.to_s.match(AREA)
    return unless match

    x1, x2, y1, y2 = match.captures
    [ range(x1, x2), range(y1, y2) ]
  end

  def range(first, last)
    a = first.to_i
    b = (last || first).to_i
    [ a, b ].min..[ a, b ].max
  end

  def covers?((xs, ys), (x, y))
    xs.cover?(x) && ys.cover?(y)
  end
end
