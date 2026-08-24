module Empire
  # Fetches one session's composited sector map live, over the protocol.
  #
  # `SectorMap.composite` (`sector_map.rb`) only lays out three inputs it is
  # handed; this is what gathers them — `xdump sect *`, `xdump sect-chr *`,
  # `map *`, `bmap *` — through `Session#run`, decodes each with the pieces
  # `xdump/` and `map.rb` already provide, and composites the result.
  #
  # `session` must be the *player's own* session, never a deity's — the same
  # caller discipline `SectorMap.composite` itself documents. This module
  # cannot enforce that; it is the caller's job (`Empire::API`'s route only
  # ever hands it the session the request's own session id names).
  module SectorMapView
    def self.fetch(session)
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      decoder = Xdump::Decoder.new(catalog)

      sects = Xdump.decode(decoder, session, "sect")
      sect_chr = Xdump.decode(decoder, session, "sect-chr")
      sighted = grid(session, "map *")
      remembered = grid(session, "bmap *")

      SectorMap.composite(sects: sects, sighted: sighted, remembered: remembered, sect_chr: sect_chr)
    end

    # `map`/`bmap` answer a sanctuary country with plain prose too, but not
    # the same prose `xdump` uses — matched the same way `CountryClaim::USAGE_LINE`
    # matches a rejected `edit`.
    def self.grid(session, command)
      raw = Map.raw_text(session.run(command))
      raise SanctuaryBlocked, raw if raw.include?("is not a legal command")

      Map.parse(raw)
    end
    private_class_method :grid
  end
end
