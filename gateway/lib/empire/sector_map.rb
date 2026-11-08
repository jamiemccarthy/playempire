module Empire
  # Composites a player's three-tier view of the world
  # into one `{x:, y:, char:, tier:, sect:}` cell per sector they know about.
  #
  # Owned (`xdump sect *`) is full detail; in sight now (`map`) and
  # remembered (`bmap`) are one character each, from Xdump::Decoder and
  # Map.parse respectively. The server already restricted `sects` to what
  # this identity owns, and `sighted`/`remembered` to what it has actually
  # seen — nothing here re-implements fog of war, it only layers three
  # already-filtered views so the richest one wins for a given sector.
  module SectorMap
    # `sects` — Xdump::Decoder#decode("sect", ...) records from *this
    #   session's own* `xdump sect *`. Never a deity's; that would leak
    #   sectors this player has not earned the right to see.
    # `sighted`, `remembered` — Map.parse cells from that session's `map`
    #   and `bmap`.
    # `sect_chr` — Xdump::Decoder#decode("sect-chr", ...) records, used to
    #   give an owned cell the same kind of `char` a map cell has, and its
    #   type's `nav` ("sea", "harbor", "bridge", "canal" or "land"), which says
    #   whether and when a ship may enter it.
    def self.composite(sects:, sighted:, remembered:, sect_chr:)
      chr_by_uid = sect_chr.to_h { |record| [ record[:uid], record ] }

      cells = {}
      remembered.each { |cell| cells[[ cell[:x], cell[:y] ]] = layer(cell, :remembered) }
      sighted.each { |cell| cells[[ cell[:x], cell[:y] ]] = layer(cell, :sighted) }
      sects.each { |sect| cells[[ sect[:xloc], sect[:yloc] ]] = owned_layer(sect, chr_by_uid) }

      cells.values
    end

    def self.layer(cell, tier)
      { x: cell[:x], y: cell[:y], char: cell[:char], tier: tier, sect: nil }
    end
    private_class_method :layer

    # `new_char` is the designation the sector takes at the next update, which
    # `designate` sets instead of `des` once a sector is 5% efficient.
    def self.owned_layer(sect, chr_by_uid)
      chr = chr_by_uid.fetch(sect[:des])
      { x: sect[:xloc], y: sect[:yloc], char: chr.fetch(:mnem),
        new_char: chr_by_uid[sect[:newdes]]&.fetch(:mnem), nav: chr[:nav], tier: :owned, sect: sect }
    end
    private_class_method :owned_layer
  end
end
