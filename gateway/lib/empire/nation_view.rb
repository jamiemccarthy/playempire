module Empire
  # Fetches one session's nation status live: the country's own summary
  # record (`xdump country *`) plus every unit it owns, ship, plane, land
  # unit and nuke alike.
  #
  # Like the sector map, this is an xdump-backed structured table; it
  # reuses Xdump.decode's sanctuary-detection rather than inventing a second
  # copy of it.
  #
  # `session` must be the *player's own* session, never a deity's — the same
  # caller discipline SectorMapView documents. A deity's unit dump has no
  # ownership filter at all.
  module NationView
    UNIT_TABLES = { ships: "ship", planes: "plane", land: "land", nukes: "nuke" }.freeze

    def self.fetch(session)
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      decoder = Xdump::Decoder.new(catalog)

      country = Xdump.decode(decoder, session, "country").first
      units = UNIT_TABLES.transform_values { |table| units_of(decoder, session, table) }

      { country: country }.merge(units)
    end

    # A unit's `type` field is a foreign key into `<table>-chr`, the table of
    # unit-type definitions — not a symbol table (`Xdump::Catalog#symbol_table?`
    # is false for it, since it carries dozens of columns, not two), so
    # Decoder leaves it as the raw id for the caller to resolve. Same pattern
    # SectorMap uses to turn a sector's `des` into `sect-chr`'s mnemonic.
    #
    # `<table>-chr` is itself gated, not by ownership but by the country's
    # tech level (`xdvisible()` again, verified live: a fresh country sees 3
    # of 37 ship types): a type is listed only when its tech is at most 1.25 ×
    # the country's. A country can still own a unit above that — captured,
    # bought, or built for it by the deity — so a unit whose type has no row
    # keeps its raw `type` and gets nil for every type field.
    #
    # Besides the type's name, each unit carries its type's flags (`type_flags`,
    # the names of the bits set) and, for a ship, its firing range
    # (`type_frnge`), which is what Rails reads to tell a military type from an
    # economic one.
    #
    # A ship also carries `type_stats`, how many planes, helicopters, light
    # planes and land units its type holds and its capacity for each item, and
    # `figures`, its own speed, firing range and guns (.ship_figures).
    SHIP_TYPE_STATS = %i[nplanes nchoppers nxlight nland].freeze
    SHIP_ITEMS = %i[civil milit shell gun petrol iron dust bar food oil lcm hcm uw rad].freeze

    def self.units_of(decoder, session, table)
      records = Xdump.decode(decoder, session, table)
      return [] if records.empty?

      figures = table == "ship" ? ship_figures(session) : {}
      type_by_id = Xdump.decode(decoder, session, "#{table}-chr").to_h { |chr| [ chr.fetch(:type), chr ] }
      records.map do |record|
        chr = type_by_id[record[:type]]
        type_fields = { type_name: chr&.fetch(:name), type_flags: chr&.fetch(:flags) }
        if table == "ship"
          type_fields[:type_frnge] = chr&.fetch(:frnge)
          type_fields[:type_stats] = chr && chr.slice(*SHIP_TYPE_STATS).merge(capacity: chr.slice(*SHIP_ITEMS))
          type_fields[:figures] = figures[record[:uid]]
        end
        record.merge(type_fields)
      end
    end
    private_class_method :units_of

    # One ship's line of `sstat`: its number, type, sector, efficiency and tech,
    # then five figures under the headings def, spd, vis, rng and fir.
    SSTAT_SHIP = /\A\s*(?<uid>\d+) .+\s-?\d+,-?\d+\s+\d+%\s+\d+\s+-?\d+\s+(?<spd>\d+)\s+\d+\s+(?<rng>\d+)\s+(?<fir>\d+)\s*\z/

    # Every ship's own speed, firing range and guns by ship number, from
    # Empire's `sstat`, which costs no BTUs. They depend on the ship's tech as
    # well as its type, and no xdump table has them.
    def self.ship_figures(session)
      Xdump.raw_text(session.run("sstat *")).each_line.filter_map do |line|
        ship = SSTAT_SHIP.match(line)
        next unless ship

        [ ship[:uid].to_i, { speed: ship[:spd].to_i, firing_range: ship[:rng].to_i, guns: ship[:fir].to_i } ]
      end.to_h
    end
    private_class_method :ship_figures
  end
end
