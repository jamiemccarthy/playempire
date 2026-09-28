module Empire
  # Reads the diplomatic relations table (`xdump relat`) and decodes it into
  # name-keyed records with the shared xdump decoder.
  #
  # This must run on a *deity* session, never a player's own — a mortal dump
  # masks each relation it does not want to reveal as unknown (hide_unknown in
  # src/lib/common/nstreval.c), so only the deity sees every country's actual
  # attitudes. Rails uses the result to decide who an "allies" message reaches
  # (AD3): reading live is the point, so a `declare` in Empire changes the
  # next allied broadcast immediately.
  module RelationsView
    # Returns an array of decoded relation records, one per country, each with
    # `:uid` (the Empire country number) and `:relations` — an array indexed
    # by country number whose entries are the relation the owner holds toward
    # that country ("allied", "hostile", ...) or nil where the view does not
    # know it.
    def self.fetch(session)
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      decoder = Xdump::Decoder.new(catalog)
      Xdump.decode(decoder, session, "relat")
    end
  end
end
