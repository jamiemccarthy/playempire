module MapsHelper
  # The x and y coordinates the grid spans, in the same top-to-bottom,
  # left-to-right order .map_grid's rows and columns use — for the table's
  # own header row and header column.
  def map_bounds(cells)
    return [ [], [] ] if cells.empty?

    xs = cells.map { |cell| cell["x"] }
    ys = cells.map { |cell| cell["y"] }
    [ (xs.min..xs.max).to_a, (ys.min..ys.max).to_a ]
  end

  # A rectangular grid of rows, each row an array of cells (or nil for a
  # sector nobody has ever reported — including every checkerboard blank,
  # since Empire only ever occupies sectors where x + y is even). Bounded to
  # the cells actually returned rather than the whole world, so an early game
  # with little explored renders a small grid instead of a mostly-empty one.
  def map_grid(cells)
    return [] if cells.empty?

    by_xy = cells.index_by { |cell| [ cell["x"], cell["y"] ] }
    xs = cells.map { |cell| cell["x"] }
    ys = cells.map { |cell| cell["y"] }

    (ys.min..ys.max).map { |y| (xs.min..xs.max).map { |x| by_xy[[ x, y ]] } }
  end

  # Allegiance, not emphasis — same reasoning as .pe-transcript__own for the
  # plain-text map in the transcript. "sighted" and "remembered" both read as
  # someone else's or nobody's territory, so both take the neutral token;
  # only what the player owns gets picked out.
  def map_cell_class(cell)
    return "pe-map__cell--empty" if cell.nil?

    cell["tier"] == "owned" ? "pe-map__cell--own" : "pe-map__cell--#{cell['tier']}"
  end
end
