module Empire
  # The player's distribution routes, live: for each sector the player owns
  # whose distribution center is another sector, the path Empire's own
  # `bestpath` gives from the sector to its center. `xdump sect *` and
  # `bestpath` both cost no BTUs.
  #
  # A sector's center is itself until `distribute` sets another (takeover.c),
  # and the update distributes only from a sector whose center is elsewhere
  # (`assemble_dist_paths` in the server's update/finish.c). The update moves
  # goods at the cost of the cheapest owned path, which is what `bestpath`
  # reports.
  #
  # `session` must be the player's own session: `xdump sect *` then lists only
  # the player's own sectors, and `bestpath` only paths through them.
  module DistributionView
    # Each route is one command, so a very large country is cut off here
    # rather than holding the session for minutes.
    MAX_ROUTES = 400

    BEST = /\ABest path from -?\d+,-?\d+ to -?\d+,-?\d+ is ([yugjbn]*)h \(cost [\d.]+\)\z/

    def self.fetch(session)
      catalog = Xdump::Catalog.new { |command| Xdump.raw_text(session.run(command)) }
      routes(Xdump.decode(Xdump::Decoder.new(catalog), session, "sect"), session)
    end

    # [{x:, y:, dist_x:, dist_y:, path:}], `path` being the direction letters
    # ending in "h", or nil when Empire has no owned path or one too long to
    # print whole.
    def self.routes(sects, session)
      distributing = sects.reject { |sect| sect[:xdist] == sect[:xloc] && sect[:ydist] == sect[:yloc] }
      distributing.first(MAX_ROUTES).map do |sect|
        from = "#{sect[:xloc]},#{sect[:yloc]}"
        to = "#{sect[:xdist]},#{sect[:ydist]}"
        { x: sect[:xloc], y: sect[:yloc], dist_x: sect[:xdist], dist_y: sect[:ydist],
          path: path_in(Xdump.raw_text(session.run("bestpath #{from} #{to}"))) }
      end
    end

    def self.path_in(text)
      text.each_line do |line|
        match = BEST.match(line.strip)
        return "#{match[1]}h" if match
      end
      nil
    end
    private_class_method :path_in
  end
end
