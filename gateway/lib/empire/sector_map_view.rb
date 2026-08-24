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
    # Raised when the session's country has not yet run `break`. A sanctuary
    # country cannot run `xdump sect`, `map`, or `bmap` at all — `PLAN.md`
    # §2.5 calls sanctuary "a text-only tutorial phase" for exactly this
    # reason — so there is nothing to composite until it does.
    class SanctuaryBlocked < StandardError; end

    def self.fetch(session)
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      decoder = Xdump::Decoder.new(catalog)

      sects = decode(decoder, session, "sect")
      sect_chr = decode(decoder, session, "sect-chr")
      sighted = grid(session, "map *")
      remembered = grid(session, "bmap *")

      SectorMap.composite(sects: sects, sighted: sighted, remembered: remembered, sect_chr: sect_chr)
    end

    # The server answers a denied table with plain prose rather than an
    # XDUMP header, which `Xdump::Parser.parse` would otherwise fail on with
    # a much less specific `ArgumentError`. Version-specific wording, matched
    # the same way `CountryClaim::USAGE_LINE` matches a rejected `edit`.
    def self.decode(decoder, session, table_name)
      raw = Xdump.raw_text(session.run("xdump #{table_name} *"))
      raise SanctuaryBlocked, raw if raw.start_with?("Access to table")

      decoder.decode(table_name, Xdump::Parser.parse(raw))
    end
    private_class_method :decode

    def self.grid(session, command)
      raw = Map.raw_text(session.run(command))
      raise SanctuaryBlocked, raw if raw.include?("is not a legal command")

      Map.parse(raw)
    end
    private_class_method :grid
  end
end
