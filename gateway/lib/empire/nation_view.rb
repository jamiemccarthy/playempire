module Empire
  # Fetches one session's nation status live: the country's own summary
  # record (`xdump country *`) plus every unit it owns, ship, plane, land
  # unit and nuke alike.
  #
  # `PLAN.md` §7 groups these with the sector map as "structured tables...
  # all xdump-backed, all straightforward once the sector map works" — this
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
    # of 37 ship types) — always a superset of whatever the country has
    # actually built, since tech only rises.
    def self.units_of(decoder, session, table)
      records = Xdump.decode(decoder, session, table)
      return [] if records.empty?

      name_by_type = Xdump.decode(decoder, session, "#{table}-chr").to_h { |chr| [ chr[:type], chr[:name] ] }
      records.map { |record| record.merge(type_name: name_by_type.fetch(record[:type])) }
    end
    private_class_method :units_of
  end
end
