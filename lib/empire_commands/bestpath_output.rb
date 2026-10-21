module EmpireCommands
  # Reads what Empire's `bestpath` prints (src/lib/commands/best.c, `c_bestpath`).
  #
  # For two sectors the player owns it prints one of:
  #
  #   Best path from 2,0 to 6,2 is jjnnh (cost 1.200)
  #   No owned path from 2,0 to 6,2 exists!
  #
  # A path too long for the server's 1024-character buffer ends in "..."
  # instead of "h"; it is cut short, so it is not a route to offer. A sector
  # the player does not own prints nothing at all.
  module BestpathOutput
    BEST = /\ABest path from -?\d+,-?\d+ to -?\d+,-?\d+ is ([yugjbn]*)h \(cost [\d.]+\)\z/

    # The direction letters, ending in `h`, or nil when Empire printed no usable path.
    def self.path(text)
      text.to_s.each_line do |line|
        match = BEST.match(line.strip)
        return "#{match[1]}h" if match
      end
      nil
    end
  end
end
