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

  # Whether x,y names a sector at all. Empire's hex grid only has sectors
  # where x + y is even; the grid positions between them are spacing.
  def map_sector?(x, y)
    (x + y).even?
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
  #
  # An owned sector's figures are the sector panel's, under the same labels
  # and in the same order (map_cell_stat_groups), one group to a line. Under
  # the designation is its name on a line of its own, as in the panel, or,
  # with a change waiting, "becomes h at the next update", where the panel
  # has room only for "(→ harbor)".
  # `food:` is whether the game uses food; without it, food and fertility are
  # left out.
  def map_cell_tooltip(cell, x, y, food:)
    return "(#{x}, #{y})" if cell.nil?

    lines = [ "(#{x}, #{y})  #{TOOLTIP_TIER_LABEL.fetch(cell['tier'], cell['tier'])}" ]
    sect = cell["sect"]
    return lines.join("\n") unless sect

    groups = map_cell_stat_groups(sect, food: food)
    lines << ([ "Des #{map_cell_designation_text(cell)}" ] + stat_texts(groups.first)).join("  ")
    pending = map_cell_pending_designation(cell)
    if pending
      lines << "becomes #{pending} at the next update"
    elsif (name = designation_name(cell["char"]))
      lines << "(#{name})"
    end
    groups.drop(1).each { |group| lines << stat_texts(group).join("  ") }
    lines.concat(map_cell_distribution_lines(sect))
    lines.join("\n")
  end

  # An owned sector's figures as [label, value, full name], in the groups the
  # hover puts on one line each and the panel lists in the same order:
  #   efficiency and mobility;
  #   the people, always (and food, in a game with food);
  #   any other item the sector holds;
  #   what is in the ground (fertility only in a game with food).
  def map_cell_stat_groups(sect, food:)
    always = %w[civil milit uw]
    always << "food" if food
    items = SectorUnits::CARGO.filter_map do |field, label, name|
      next if field == "food" && !food

      [ field, [ label, sect[field].to_i, name ] ]
    end.to_h

    [
      [ [ "Eff", "#{sect['effic'].to_i}%", "Efficiency" ], [ "Mob", sect["mobil"].to_i, "Mobility" ] ],
      always.map { |field| items.fetch(field) },
      items.except(*always).values.select { |_, value, _| value.positive? },
      SECTOR_GROUND_COLUMNS.filter_map do |label, field, name|
        [ label, sect[field].to_i, name ] unless field == "fert" && !food
      end
    ].reject(&:empty?)
  end

  # Where an owned sector distributes to, when its center is another sector
  # (a sector's center is itself until `distribute` sets one), and each item's
  # threshold above 0, keyed by the `xdump sect` field for that item: the
  # item's letter and "_dist" (R-129).
  def map_cell_distribution(sect)
    own = sect["xdist"] == sect["xloc"] && sect["ydist"] == sect["yloc"]
    { center: own || sect["xdist"].nil? ? nil : "#{sect['xdist']},#{sect['ydist']}",
      thresholds: SectorUnits::CARGO.filter_map do |column, label, name|
        threshold = sect["#{column[0]}_dist"].to_i
        [ column, label, name, threshold ] if threshold.positive?
      end }
  end

  def map_cell_distribution_lines(sect)
    distribution = map_cell_distribution(sect)
    lines = []
    lines << "Distributes to #{distribution[:center]}" if distribution[:center]
    if distribution[:thresholds].any?
      lines << "Thresholds: #{distribution[:thresholds].map { |_, label, _, value| "#{label} #{value}" }.join('  ')}"
    end
    lines
  end

  # The designation an owned sector takes at the next update, when it differs
  # from the one it has: `designate` changes a sector 5% efficient or more only
  # at the update. Nil otherwise.
  def map_cell_pending_designation(cell)
    pending = cell&.dig("new_char")
    pending if pending.present? && pending != cell["char"]
  end

  # A designation as the player reads it, with any pending change: "-" or "- → h".
  def map_cell_designation_text(cell)
    [ cell["char"], map_cell_pending_designation(cell) ].compact.join(" → ")
  end

  # The layers the map can show (R-96), in the order the picker lists them.
  # The value is what map_interaction_controller.js switches on. Each colors
  # the owned sectors, except Distribution, which draws the player's
  # distribution routes over the map instead (R-129).
  MAP_LAYERS = [
    [ "none", "None" ],
    [ "efficiency", "Efficiency" ],
    [ "mobility", "Mobility" ],
    [ "civilians", "Civilians" ],
    [ "military", "Military" ],
    [ "food", "Food" ],
    [ "distribution", "Distribution" ]
  ].freeze

  # The layers a game offers: food only where Empire says it can run short.
  def map_layers(food:)
    food ? MAP_LAYERS : MAP_LAYERS.reject { |value, _| value == "food" }
  end

  # Line drawings for the map's buttons, on a 16-unit square, stroked in the
  # text color. Each name is a MAP_LAYERS value, a zoom direction, or "open"
  # for the button that shows the map full-size.
  MAP_ICON_PATHS = {
    "none" => "M8 2a6 6 0 1 1 0 12A6 6 0 0 1 8 2zM3.8 12.2l8.4-8.4",
    "efficiency" => "M2.5 12a5.5 5.5 0 0 1 11 0M8 12l3-4.5",
    "mobility" => "M3 4l4 4-4 4M9 4l4 4-4 4",
    "civilians" => "M8 2.5a2.5 2.5 0 1 1 0 5 2.5 2.5 0 0 1 0-5zM3 14c0-3 2.2-5 5-5s5 2 5 5",
    "military" => "M8 1.5l5.5 2v4c0 3.5-2.5 6-5.5 7-3-1-5.5-3.5-5.5-7v-4z",
    "food" => "M8 15V2M8 5L5.5 3.5M8 5l2.5-1.5M8 8.5L5.5 7M8 8.5l2.5-1.5M8 12l-2.5-1.5M8 12l2.5-1.5",
    "distribution" => "M2.5 2.5l4 4M2.5 13.5l4-4M14 8H9.5M8 6.5a1.5 1.5 0 1 1 0 3 1.5 1.5 0 0 1 0-3z",
    "zoom_out" => "M3 8h10",
    "zoom_in" => "M3 8h10M8 3v10",
    "open" => "M2 6V2h4M10 2h4v4M14 10v4h-4M6 14H2v-4M2 2l4 4M14 2l-4 4M14 14l-4-4M2 14l4-4"
  }.freeze

  def map_icon(name)
    tag.svg(tag.path(d: MAP_ICON_PATHS.fetch(name)),
            class: "pe-map-controls__icon", viewBox: "0 0 16 16", "aria-hidden": "true",
            fill: "none", stroke: "currentColor", "stroke-width": "1.5",
            "stroke-linecap": "round", "stroke-linejoin": "round")
  end

  # A designation's name for the sector inspector, shortened where the full
  # name is too wide for the panel's column.
  DESIGNATION_SHORT_NAMES = {
    "uranium mine" => "uranium", "defense plant" => "defense", "shell industry" => "shells",
    "light manufacturing" => "light mfg", "heavy manufacturing" => "heavy mfg",
    "technical center" => "tech center", "nuclear plant" => "nuclear", "library/school" => "library",
    "radar installation" => "radar", "headquarters" => "HQ", "enlistment center" => "enlistment",
    "agribusiness" => "agri"
  }.freeze

  def designation_name(char)
    name = EmpireCommands::PromptTranslator::DESIGNATIONS[char]
    name && DESIGNATION_SHORT_NAMES.fetch(name, name)
  end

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
  def map_cell_sector_json(cell, food:)
    sect = cell&.dig("sect")
    return nil unless sect

    {
      effic: sect["effic"], road: sect["road"], mobil: sect["mobil"], nav: cell["nav"],
      pending_designation: map_cell_pending_designation(cell),
      designation_name: designation_name(map_cell_pending_designation(cell) || cell["char"]),
      items: ITEM_FIELDS.transform_values { |field| sect[field] }.compact,
      stats: map_cell_stat_groups(sect, food: food).flatten(1),
      distribution: map_cell_distribution(sect).then do |distribution|
        { center: distribution[:center],
          thresholds: distribution[:thresholds].map { |_, label, name, value| [ label, value, name ] } }
      end
    }.to_json
  end

  # The in-ground figures the sector panel and hover show: a label, the
  # `xdump sect` field and the full name, in the same relative order as the
  # sector table.
  SECTOR_GROUND_COLUMNS = [
    [ "Fert", "fert", "Fertility" ], [ "Ore", "min", "Iron ore in the ground" ],
    [ "Gold", "gold", "Gold in the ground" ], [ "Crude", "ocontent", "Oil in the ground" ],
    [ "Uran", "uran", "Uranium in the ground" ]
  ].freeze

  # The sector table's columns after the coordinates and designation (R-99):
  # a heading and the `xdump sect` field it shows, in the order the sector
  # panel and hover list them (map_cell_stat_groups): efficiency and mobility,
  # people, goods, then what is in the ground.
  SECTOR_TABLE_COLUMNS = [
    [ "Eff", "effic" ], [ "Mob", "mobil" ], [ "Civ", "civil" ], [ "Mil", "milit" ], [ "Uw", "uw" ],
    [ "Food", "food" ], [ "Iron", "iron" ], [ "Dust", "dust" ], [ "Oil", "oil" ],
    [ "Fert", "fert" ], [ "Ore", "min" ], [ "Gold", "gold" ], [ "Crude", "ocontent" ], [ "Uran", "uran" ]
  ].freeze

  # The sector table's columns for a game: food and fertility only in a game
  # with food.
  def sector_table_columns(food:)
    food ? SECTOR_TABLE_COLUMNS : SECTOR_TABLE_COLUMNS.reject { |_, field| %w[food fert].include?(field) }
  end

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

  private

  def stat_texts(group)
    group.map { |label, value, _| "#{label} #{value}" }
  end
end
