module EmpireCommands
  # Reads what Empire's `bestpath` prints (src/lib/commands/best.c, `c_bestpath`).
  #
  # For each pair of sectors the player owns it prints one of:
  #
  #   Best path from 2,0 to 6,2 is jjnnh (cost 1.200)
  #   No owned path from 2,0 to 6,2 exists!
  #
  # A path too long for the server's 1024-character buffer ends in "..."
  # instead of "h"; it is cut short, so it is not a route to offer. A sector
  # the player does not own prints nothing at all, so a range of sectors
  # (`bestpath 0,0 @4,0:1`) prints a line for each owned sector in it.
  module BestpathOutput
    BEST = /\ABest path from -?\d+,-?\d+ to (-?\d+),(-?\d+) is ([yugjbn]*)(h|\.\.\.) \(cost (\d+(?:\.\d+)?)\)\z/
    NONE = /\ANo owned path from -?\d+,-?\d+ to (-?\d+),(-?\d+) exists!\z/

    # One line of the output: where it goes, its letters ending in `h` (nil
    # for no owned path or one cut short), and its cost.
    Route = Data.define(:to_x, :to_y, :path, :cost)

    # The direction letters of the first usable path, ending in `h`, or nil
    # when Empire printed none.
    def self.path(text)
      routes(text).find(&:path)&.path
    end

    # Every line Empire printed, in order.
    def self.routes(text)
      text.to_s.each_line.filter_map do |line|
        line = line.strip
        if (match = BEST.match(line))
          Route.new(to_x: match[1].to_i, to_y: match[2].to_i,
                    path: (match[4] == "h" ? "#{match[3]}h" : nil), cost: match[5].to_f)
        elsif (match = NONE.match(line))
          Route.new(to_x: match[1].to_i, to_y: match[2].to_i, path: nil, cost: nil)
        end
      end
    end

    # The route for an `explore` to (to_x, to_y), from the output of
    # `bestpath <start> @to_x,to_y:1`, which has a line for the destination
    # and each of its six neighbors that the player owns. Empire routes an
    # explore through owned sectors only, and the last step may go into one
    # not owned yet. So an owned destination gets its own route; otherwise
    # the cheapest owned neighbor's route, its `h` replaced by the step into
    # the destination. Entering the destination costs the same from any
    # neighbor, so that is the cheapest route. nil when there is none.
    def self.explore_path(text, to_x:, to_y:, world_x: nil, world_y: nil)
      same = ->(x, y) { Empire::Directions.wrap(x, world_x) == Empire::Directions.wrap(to_x, world_x) &&
                        Empire::Directions.wrap(y, world_y) == Empire::Directions.wrap(to_y, world_y) }
      found = routes(text)
      destination = found.find { |route| same.(route.to_x, route.to_y) }
      return destination.path if destination

      steps = found.select(&:path).filter_map do |route|
        step = Empire::Directions.step_between(route.to_x, route.to_y, to_x, to_y, world_x: world_x, world_y: world_y)
        [ route, step ] if step
      end
      route, step = steps.min_by { |candidate, _| candidate.cost }
      "#{route.path.delete_suffix("h")}#{step}h" if route
    end
  end
end
