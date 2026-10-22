module MapsHelper
  TOOLTIP_TIER_LABEL = { "owned" => "Owned", "sighted" => "In sight", "remembered" => "Remembered" }.freeze

  # The x and y coordinates the grid spans, in the same top-to-bottom,
  # left-to-right order .map_grid's rows and columns use — so each cell can
  # be paired back up with its own coordinates for its hover tooltip.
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

  # What a cell's hover tooltip shows, now that the grid no longer prints an
  # axis row/column for coordinates. `census`/`resource` only ever report a
  # country's own sectors (`cens.c`/`reso.c` both skip a sector this identity
  # doesn't own) — so only an owned cell's `sect` data (already fetched in
  # bulk via `xdump sect`, not a per-sector call) has anything beyond
  # coordinates and allegiance to show.
  def map_cell_tooltip(cell, x, y)
    return "(#{x}, #{y})" if cell.nil?

    lines = [ "(#{x}, #{y})  #{TOOLTIP_TIER_LABEL.fetch(cell['tier'], cell['tier'])}" ]
    lines.concat(map_cell_sect_lines(cell["sect"])) if cell["sect"]
    lines.join("\n")
  end

  # The layers the map can be coloured by (R-96), in the order the picker
  # lists them. The value is what map_interaction_controller.js switches on.
  MAP_LAYERS = [
    [ "designation", "Designation" ],
    [ "efficiency", "Efficiency" ],
    [ "mobility", "Mobility" ],
    [ "civilians", "Civilians" ],
    [ "food", "Food" ]
  ].freeze

  # Item letters (src/lib/global/item.config) and the `xdump sect` field that
  # holds each one's stock.
  ITEM_FIELDS = {
    "c" => "civil", "m" => "milit", "s" => "shell", "g" => "gun", "p" => "petrol",
    "i" => "iron", "d" => "dust", "b" => "bar", "f" => "food", "o" => "oil",
    "l" => "lcm", "h" => "hcm", "u" => "uw", "r" => "rad"
  }.freeze

  # What the map's route check needs to estimate a move's mobility cost from
  # an owned sector: efficiency and roads (which set the cost of entering it),
  # the mobility it has to spend, and its stock of each item (a move of more
  # than the sector holds moves what it holds). JSON for a data attribute;
  # nil for a cell with no `xdump sect` record.
  def map_cell_sector_json(cell)
    sect = cell&.dig("sect")
    return nil unless sect

    {
      effic: sect["effic"], road: sect["road"], mobil: sect["mobil"],
      items: ITEM_FIELDS.transform_values { |field| sect[field] }.compact,
      ground: SECTOR_GROUND_COLUMNS.map { |label, field| [ label, sect[field] ] }
    }.to_json
  end

  # The in-ground figures the sector panel beside the map shows: a label and the
  # `xdump sect` field, in the same relative order as the sector table.
  SECTOR_GROUND_COLUMNS = [
    [ "Fert", "fert" ], [ "Ore", "min" ], [ "Gold", "gold" ], [ "Crude", "ocontent" ], [ "Uran", "uran" ]
  ].freeze

  # The sector table's columns after the coordinates and designation (R-99):
  # a heading and the `xdump sect` field it shows, ordered from what matters
  # early in the game to what matters late. In-ground figures (fert, ore, gold,
  # crude, uran) are interleaved with stock figures (food, iron, oil, dust).
  SECTOR_TABLE_COLUMNS = [
    [ "Eff", "effic" ], [ "Mob", "mobil" ], [ "Civ", "civil" ], [ "Mil", "milit" ],
    [ "Food", "food" ], [ "Fert", "fert" ], [ "Ore", "min" ], [ "Gold", "gold" ],
    [ "Iron", "iron" ], [ "Crude", "ocontent" ], [ "Uran", "uran" ],
    [ "Oil", "oil" ], [ "Dust", "dust" ]
  ].freeze

  # The player's own sectors, taken from the cells the map already read: only
  # an owned cell carries `xdump sect` data, so this lists nothing else.
  def sector_table_cells(cells)
    cells.select { |cell| cell["tier"] == "owned" && cell["sect"] }
         .sort_by { |cell| [ cell["y"], cell["x"] ] }
  end

  # A sector's coordinates as the same button the transcript uses, so a click
  # selects the sector on the map.
  def sector_coordinate_button(cell)
    tag.button("#{cell['x']},#{cell['y']}", type: "button", class: "pe-transcript__coord",
                                            data: { coordinate_x: cell["x"], coordinate_y: cell["y"] })
  end

  # The sector inspector's buttons: a label and the command line it fills in,
  # with %s standing for the selected sector's "x,y". Each follows the form in
  # lib/empire_commands/command_table.rb (`designate <SECTS> <type>`,
  # `move <COMM> <SECT> ...`, `build <s|l|b|p|n|t> <SECTS> ...`,
  # `census <SECTS>`, `distribute <SECTS> ...`); the player finishes and sends
  # the line (D-57).
  SECTOR_COMMANDS = [
    [ "Designate", "designate %s " ],
    [ "Distribute", "distribute %s " ],
    [ "Census", "census %s" ]
  ].freeze

  # The two commands whose first argument the player picks from a row of
  # choices on the card rather than from a default. "move" offers the
  # commodities the sector holds (the controller builds that row); "build"
  # offers these, the letters `build` reads as its first argument (buil.c).
  SECTOR_BUILD_KINDS = [
    [ "ship", "s" ],
    [ "land unit", "l" ],
    [ "plane", "p" ],
    [ "bridge span", "b" ],
    [ "nuke", "n" ],
    [ "tower", "t" ]
  ].freeze

  private

  def map_cell_sect_lines(sect)
    [
      "effic #{sect['effic']}%  mobil #{sect['mobil']}",
      "civ #{sect['civil']}  mil #{sect['milit']}  uw #{sect['uw']}  food #{sect['food']}",
      "min #{sect['min']}  gold #{sect['gold']}  fert #{sect['fert']}  oil #{sect['ocontent']}  uran #{sect['uran']}"
    ]
  end
end
