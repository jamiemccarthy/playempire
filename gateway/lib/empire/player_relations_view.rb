module Empire
  # Reads the diplomatic relations table (`xdump relat`) from the *player's own*
  # session, so Empire applies its own masking for that country.
  #
  # What the server returns to a player (src/lib/commands/xdump.c `xdvisible`
  # has no rule for the relat table, so every country's row is listed; the
  # masking is per value, in src/lib/common/nstreval.c): when the game has the
  # HIDDEN option, a relation is replaced by "unknown" unless the player is in
  # contact with both the row's country and the column's country. Without
  # HIDDEN every value shows. A country still in sanctuary is refused the whole
  # table, which Xdump.decode reports as SanctuaryBlocked.
  #
  # The result has the same shape as RelationsView.fetch: one record per
  # country with `:uid` and `:relations`, an array indexed by country number.
  # RelationsView is the deity-only read of the same table, for admin use; this
  # one never needs, and must never be given, a deity session.
  module PlayerRelationsView
    def self.fetch(session)
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      Xdump.decode(Xdump::Decoder.new(catalog), session, "relat")
    end
  end
end
