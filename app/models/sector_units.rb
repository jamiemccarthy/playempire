# The player's own ships, grouped by the sector they are in, for the map's
# sector hover (R-97) and the sector info pane (R-95). Built from the Nation
# pane's data (the gateway's **nation view**), so it costs no Empire call; the
# page carries the result as JSON and map_interaction_controller.js only
# renders it.
#
# Each sector, keyed "x,y", has:
#   "hover"  — lines for the tooltip: one per fleet ("fleet a: 2 destroyers"),
#              then the ships in no fleet on a line with no label
#   "groups" — the same grouping for the pane, each ship with a title, its
#              figures as [label, value, full name] and a list of notes
class SectorUnits
  # Ship cargo in xdump's column order: [column, short label, full name]. The
  # short labels are the sector info pane's (ITEMS in
  # map_interaction_controller.js).
  SHIP_CARGO = [
    [ "civil", "Civ", "Civilians" ], [ "milit", "Mil", "Military" ], [ "shell", "Shell", "Shells" ],
    [ "gun", "Gun", "Guns" ], [ "petrol", "Pet", "Petrol" ], [ "iron", "Iron", "Iron ore" ],
    [ "dust", "Dust", "Gold dust" ], [ "bar", "Bar", "Gold bars" ], [ "food", "Food", "Food" ],
    [ "oil", "Oil", "Oil" ], [ "lcm", "Lcm", "Light construction materials" ],
    [ "hcm", "Hcm", "Heavy construction materials" ], [ "uw", "Uw", "Uncompensated workers" ],
    [ "rad", "Rad", "Radioactive materials" ]
  ].freeze

  # Empire's retreat flag for "retreat together with the fleet"; the others
  # are conditions that trigger the retreat.
  RETREAT_GROUP_FLAG = "group".freeze

  def initialize(nation)
    @ships = nation.fetch("ships", [])
    @aboard = { "Planes" => nation.fetch("planes", []), "Land units" => nation.fetch("land", []) }
  end

  def to_h
    @ships.group_by { |ship| "#{ship['xloc']},#{ship['yloc']}" }.transform_values do |ships|
      fleets = ships.group_by { |ship| ship["fleet"].to_s }
                    .sort_by { |letter, _| [ letter.empty? ? 1 : 0, letter.downcase, letter.swapcase ] }
      { "hover" => fleets.map { |letter, members| hover_line(letter, members) },
        "groups" => fleets.map { |letter, members| pane_group(letter, members) } }
    end
  end

  # A unit's type name without Empire's short code: "frg  frigate" → "frigate".
  # A type the country's tech can't see has no name (R-18).
  def self.type_name(unit)
    unit["type_name"]&.split(/\s+/, 2)&.last || "unknown type #{unit['type']}"
  end

  private

  # Named ships by name, then the rest by type with a count, each alphabetical.
  def hover_line(letter, ships)
    named, unnamed = ships.partition { |ship| ship["name"].present? }
    names = named.map { |ship| ship["name"] }.sort_by(&:downcase)
    types = unnamed.map { |ship| self.class.type_name(ship) }.tally.sort_by { |type, _| type.downcase }
                   .map { |type, count| counted(type, count) }
    entries = (names + types).join(", ")
    letter.empty? ? entries : "fleet #{letter}: #{entries}"
  end

  def counted(type, count)
    return type if count == 1
    return "#{count} of #{type}" if type.start_with?("unknown type ")

    "#{count} #{type.pluralize}"
  end

  def pane_group(letter, ships)
    { "title" => letter.empty? ? "No fleet" : "Fleet #{letter}",
      "ships" => ships.sort_by { |ship| ship["uid"] }.map { |ship| pane_ship(ship) } }
  end

  def pane_ship(ship)
    title = "##{ship['uid']} #{self.class.type_name(ship)}"
    title += " \"#{ship['name']}\"" if ship["name"].present?
    { "title" => title, "stats" => ship_stats(ship), "notes" => ship_notes(ship) }
  end

  # Efficiency, mobility and tech; the ship's own speed, firing range and gun
  # limit as `sstat` shows them (a firing range or gun limit of 0 left out);
  # then each item the ship carries or its type can carry, as load/capacity.
  # A ship of a type the country's tech can't see has no type figures (R-18),
  # so it shows only what it carries.
  def ship_stats(ship)
    stats = [ [ "Eff", "#{ship['effic']}%", "Efficiency" ], [ "Mob", ship["mobil"].to_s, "Mobility" ],
              [ "Tech", ship["tech"].to_s, "Tech level" ] ]
    type = ship["type_stats"]
    capacity = type ? type.fetch("capacity") : {}
    if type
      figures = ShipFigures.new(type, ship["tech"].to_i)
      stats << [ "Spd", figures.speed.to_s, "Speed" ]
      stats << [ "Rng", figures.firing_range.to_s, "Firing range, as sstat shows it" ] if figures.firing_range.positive?
      stats << [ "Fir", figures.guns.to_s, "Guns it can fire at once" ] if figures.guns.positive?
    end
    SHIP_CARGO.each do |column, label, name|
      load = ship[column].to_i
      most = capacity[column].to_i
      next unless load.positive? || most.positive?

      stats << [ label, most.positive? ? "#{load}/#{most}" : load.to_s, name ]
    end
    stats
  end

  def ship_notes(ship)
    notes = @aboard.filter_map do |label, units|
      carried = units.select { |unit| unit["ship"] == ship["uid"] }.sort_by { |unit| unit["uid"] }
      holds = aboard_capacity(label, ship["type_stats"])
      next if carried.empty? && holds.nil?

      listed = carried.any? ? carried.map { |unit| "##{unit['uid']} #{self.class.type_name(unit)}" }.join(", ") : "none"
      holds ? "#{label} aboard: #{listed} (holds #{holds})" : "#{label} aboard: #{listed}"
    end
    notes << "Stopped" if ship["off"].to_i.positive?
    if ship["mission"].present? && ship["mission"] != "none"
      notes << "Mission: #{ship['mission']} at #{ship['opx']},#{ship['opy']}, radius #{ship['radius']}"
    end
    retreat = retreat_note(ship)
    notes << retreat if retreat
    notes
  end

  # What the ship's type holds of planes or land units, in words ("4 planes,
  # 2 helicopters"), or nil if none or unknown. Helicopters and extra-light
  # planes (Empire's x-light) have places of their own (`nchoppers`,
  # `nxlight`), and overflow into the plane places (`nplanes`) when those are
  # full (`ship_can_carry` in the server's src/lib/subs/plnsub.c).
  def aboard_capacity(label, type)
    return nil unless type

    counts = label == "Planes" ? { "plane" => type["nplanes"], "helicopter" => type["nchoppers"], "extra-light plane" => type["nxlight"] }
                               : { "land unit" => type["nland"] }
    words = counts.select { |_, count| count.to_i.positive? }.map { |word, count| "#{count} #{word.pluralize(count)}" }
    words.join(", ").presence
  end

  def retreat_note(ship)
    flags = Array(ship["rflags"])
    conditions = flags - [ RETREAT_GROUP_FLAG ]
    parts = []
    parts << "path #{ship['rpath']}" if ship["rpath"].present?
    parts << "when #{conditions.to_sentence(two_words_connector: ' or ', last_word_connector: ', or ')}" if conditions.any?
    parts << "with its fleet" if flags.include?(RETREAT_GROUP_FLAG)
    "Retreat: #{parts.join(', ')}" if parts.any?
  end
end
