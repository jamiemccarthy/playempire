# The player's own ships, planes and land units, grouped by the sector they
# are in, for the map's sector hover (R-97) and the sector info pane (R-95).
# Built from the Nation pane's data (the gateway's **nation view**), so it
# costs no Empire call; the page carries the result as JSON and
# map_interaction_controller.js only renders it.
#
# A plane or land unit aboard a ship or a land unit is listed under its
# carrier, not as if it were loose in the sector.
#
# Each sector, keyed "x,y", has:
#   "hover"  — lines for the tooltip, ships then planes then land units: one
#              per group ("fleet a: 2 destroyers", "wing a: recon"), then that
#              kind's units in no group on a line with no label
#   "labels" — the same lines for each kind ("ships", "planes", "land"), for
#              that kind's map marker
#   "groups" — the same grouping for the pane, each unit with a title, its
#              figures as [label, value, full name] and a list of notes
class SectorUnits
  # `key` is the Nation pane's name for the kind; `group` names both the
  # column holding the unit's group letter and the group in the hover; a count
  # of a type that takes no plain plural reads "2 infantry units", with
  # `counted_as`.
  Kind = Data.define(:key, :group, :none_title, :counted_as)
  KINDS = [
    Kind.new("ships", "fleet", "No fleet", "ships"),
    Kind.new("planes", "wing", "No wing", "planes"),
    Kind.new("land", "army", "No army", "units")
  ].freeze

  # The last words of type names in the standard unit configuration that take
  # no plain plural ("infantries", "f/bs").
  NO_PLURAL = %w[infantry inf armor artillery cavalry security supply f/b].freeze

  # Cargo in xdump's column order, the same for ships and land units:
  # [column, short label, full name]. The short labels are the sector info
  # pane's (ITEMS in map_interaction_controller.js).
  CARGO = [
    [ "civil", "Civ", "Civilians" ], [ "milit", "Mil", "Military" ], [ "shell", "Shell", "Shells" ],
    [ "gun", "Gun", "Guns" ], [ "petrol", "Pet", "Petrol" ], [ "iron", "Iron", "Iron ore" ],
    [ "dust", "Dust", "Gold dust" ], [ "bar", "Bar", "Gold bars" ], [ "food", "Food", "Food" ],
    [ "oil", "Oil", "Oil" ], [ "lcm", "Lcm", "Light construction materials" ],
    [ "hcm", "Hcm", "Heavy construction materials" ], [ "uw", "Uw", "Uncompensated workers" ],
    [ "rad", "Rad", "Radioactive materials" ]
  ].freeze

  # Empire's retreat flag for "retreat together with the fleet or army"; the
  # others are conditions that trigger the retreat.
  RETREAT_GROUP_FLAG = "group".freeze

  # A plane's flags, as notes (`plane_flags` in the server's symbol.c).
  PLANE_FLAG_NOTES = {
    "launched" => "Launched", "synchronous" => "In geosynchronous orbit", "airburst" => "Nuke set to airburst"
  }.freeze

  STOPPED_NOTE = "Stopped: no repairs or production until the update".freeze

  def initialize(nation)
    @units = KINDS.to_h { |kind| [ kind.key, nation.fetch(kind.key, []) ] }
    @nukes = nation.fetch("nukes", [])
  end

  def to_h
    loose = KINDS.flat_map { |kind| @units.fetch(kind.key).reject { |unit| aboard?(unit) }.map { |unit| [ kind, unit ] } }
    loose.group_by { |_, unit| "#{unit['xloc']},#{unit['yloc']}" }.transform_values do |entries|
      labels = {}
      groups = []
      KINDS.each do |kind|
        units = entries.filter_map { |entry_kind, unit| unit if entry_kind == kind }
        next if units.empty?

        by_group = units.group_by { |unit| unit[kind.group].to_s }
                        .sort_by { |letter, _| [ letter.empty? ? 1 : 0, letter.downcase, letter.swapcase ] }
        labels[kind.key] = by_group.map { |letter, members| hover_line(kind, letter, members) }
        groups.concat(by_group.map { |letter, members| pane_group(kind, letter, members) })
      end
      { "hover" => labels.values.flatten, "labels" => labels, "groups" => groups }
    end
  end

  # A unit's type name without Empire's short code: "frg  frigate" → "frigate".
  # A type the country's tech can't see has no name (R-18).
  def self.type_name(unit)
    unit["type_name"]&.split(/\s+/, 2)&.last || "unknown type #{unit['type']}"
  end

  private

  # Aboard a ship (`ship`) or a land unit (`land`): the decoder gives nil for
  # neither, and a hand-written row may give -1.
  def aboard?(unit)
    [ unit["ship"], unit["land"] ].any? { |carrier| carrier.is_a?(Integer) && carrier >= 0 }
  end

  # Named units by name, then the rest by type with a count, each alphabetical.
  # Only ships have names.
  def hover_line(kind, letter, units)
    named, unnamed = units.partition { |unit| unit["name"].present? }
    names = named.map { |unit| unit["name"] }.sort_by(&:downcase)
    types = unnamed.map { |unit| self.class.type_name(unit) }.tally.sort_by { |type, _| type.downcase }
                   .map { |type, count| counted(kind, type, count) }
    entries = (names + types).join(", ")
    letter.empty? ? entries : "#{kind.group} #{letter}: #{entries}"
  end

  def counted(kind, type, count)
    return type if count == 1
    return "#{count} of #{type}" if type.start_with?("unknown type ")
    return "#{count} #{type} #{kind.counted_as}" if NO_PLURAL.include?(type.split.last)

    "#{count} #{type.pluralize}"
  end

  def pane_group(kind, letter, units)
    { "title" => letter.empty? ? kind.none_title : "#{kind.group.capitalize} #{letter}",
      "units" => units.sort_by { |unit| unit["uid"] }.map { |unit| pane_unit(kind, unit) } }
  end

  def pane_unit(kind, unit)
    title = "##{unit['uid']} #{self.class.type_name(unit)}"
    title += " \"#{unit['name']}\"" if unit["name"].present?
    stats, notes = case kind.key
    when "ships" then [ ship_stats(unit), ship_notes(unit) ]
    when "planes" then [ plane_stats(unit), plane_notes(unit) ]
    else [ land_stats(unit), land_notes(unit) ]
    end
    { "title" => title, "stats" => stats, "notes" => notes }
  end

  def common_stats(unit)
    [ [ "Eff", "#{unit['effic']}%", "Efficiency" ], [ "Mob", unit["mobil"].to_s, "Mobility" ],
      [ "Tech", unit["tech"].to_s, "Tech level" ] ]
  end

  # Efficiency, mobility and tech; the ship's own speed, firing range and gun
  # limit as `sstat` shows them (a firing range or gun limit of 0 left out);
  # then each item the ship carries or its type can carry, as load/capacity.
  # A ship of a type the country's tech can't see has no type figures (R-18),
  # so it shows only what it carries.
  def ship_stats(ship)
    stats = common_stats(ship)
    type = ship["type_stats"]
    if type
      figures = ShipFigures.new(type, ship["tech"].to_i)
      stats << [ "Spd", figures.speed.to_s, "Speed" ]
      stats << [ "Rng", figures.firing_range.to_s, "Firing range, as sstat shows it" ] if figures.firing_range.positive?
      stats << [ "Fir", figures.guns.to_s, "Guns it can fire at once" ] if figures.guns.positive?
    end
    stats + cargo_stats(ship, type ? type.fetch("capacity") : {})
  end

  # The range it is set to fly (Empire's `range` command), and how hardened a
  # missile is in its silo.
  def plane_stats(plane)
    stats = common_stats(plane) << [ "Rng", plane["range"].to_s, "Range it is set to fly" ]
    stats << [ "Hard", plane["harden"].to_s, "Hardened in its silo" ] if plane["harden"].to_i.positive?
    stats
  end

  # Fortification, the efficiency it retreats below (Empire's `morale`), and
  # what it carries.
  def land_stats(land)
    common_stats(land) + [
      [ "Fort", land["harden"].to_s, "Fortification" ],
      [ "Ret", "#{land['retreat']}%", "Retreats when its efficiency falls below this" ]
    ] + cargo_stats(land, {})
  end

  # Each item carried, or carryable, as load/capacity where the capacity is
  # known and as the load alone where it isn't.
  def cargo_stats(unit, capacity)
    CARGO.filter_map do |column, label, name|
      load = unit[column].to_i
      most = capacity[column].to_i
      next unless load.positive? || most.positive?

      [ label, most.positive? ? "#{load}/#{most}" : load.to_s, name ]
    end
  end

  def ship_notes(ship)
    carried = { "Planes" => carried_by(ship, "planes", "ship"), "Land units" => carried_by(ship, "land", "ship") }
    notes = carried.filter_map do |label, units|
      holds = ship_capacity(label, ship["type_stats"])
      next if units.empty? && holds.nil?

      listed = units.any? ? unit_list(units) : "none"
      holds ? "#{label} aboard: #{listed} (holds #{holds})" : "#{label} aboard: #{listed}"
    end
    notes + order_notes(ship, "fleet")
  end

  def plane_notes(plane)
    nukes = @nukes.select { |nuke| nuke["plane"] == plane["uid"] }
    notes = nukes.map { |nuke| "Carrying nuke ##{nuke['uid']} #{nuke['type_name'].to_s.squeeze(' ')}" }
    notes += Array(plane["flags"]).filter_map { |flag| PLANE_FLAG_NOTES[flag] }
    notes + order_notes(plane, nil)
  end

  def land_notes(land)
    notes = { "Planes" => carried_by(land, "planes", "land"), "Land units" => carried_by(land, "land", "land") }
            .filter_map { |label, units| "#{label} aboard: #{unit_list(units)}" if units.any? }
    notes + order_notes(land, "army")
  end

  # The units of a kind whose `column` names this carrier, in number order.
  def carried_by(carrier, kind, column)
    @units.fetch(kind).select { |unit| unit[column] == carrier["uid"] }.sort_by { |unit| unit["uid"] }
  end

  def unit_list(units)
    units.map { |unit| "##{unit['uid']} #{self.class.type_name(unit)}" }.join(", ")
  end

  # Stopped, mission, and for ships and land units their retreat orders,
  # which can say to retreat with the unit's `group` (fleet or army).
  def order_notes(unit, group)
    notes = []
    notes << STOPPED_NOTE if unit["off"].to_i.positive?
    if unit["mission"].present? && unit["mission"] != "none"
      notes << "Mission: #{unit['mission']} at #{unit['opx']},#{unit['opy']}, radius #{unit['radius']}"
    end
    retreat = group && retreat_note(unit, group)
    notes << retreat if retreat
    notes
  end

  # What the ship's type holds of planes or land units, in words ("4 planes,
  # 2 helicopters"), or nil if none or unknown. Helicopters and extra-light
  # planes (Empire's x-light) have places of their own (`nchoppers`,
  # `nxlight`), and overflow into the plane places (`nplanes`) when those are
  # full (`ship_can_carry` in the server's src/lib/subs/plnsub.c).
  def ship_capacity(label, type)
    return nil unless type

    counts = label == "Planes" ? { "plane" => type["nplanes"], "helicopter" => type["nchoppers"], "extra-light plane" => type["nxlight"] }
                               : { "land unit" => type["nland"] }
    words = counts.select { |_, count| count.to_i.positive? }.map { |word, count| "#{count} #{word.pluralize(count)}" }
    words.join(", ").presence
  end

  def retreat_note(unit, group)
    flags = Array(unit["rflags"])
    conditions = flags - [ RETREAT_GROUP_FLAG ]
    parts = []
    parts << "path #{unit['rpath']}" if unit["rpath"].present?
    parts << "when #{conditions.to_sentence(two_words_connector: ' or ', last_word_connector: ', or ')}" if conditions.any?
    parts << "with its #{group}" if flags.include?(RETREAT_GROUP_FLAG)
    "Retreat: #{parts.join(', ')}" if parts.any?
  end
end
