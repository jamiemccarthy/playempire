module Empire
  # Empire's six movement directions, from src/lib/global/dir.c's diroff[].
  # The grid is hexagonal: horizontal moves change x by 2, diagonal moves
  # change x by 1 and y by 1. Corollary: all valid sectors have an even
  # number for x+y.
  #
  #   y (up-left)    dx=-1, dy=-1
  #   u (up-right)   dx=+1, dy=-1
  #   g (left)       dx=-2, dy= 0
  #   j (right)      dx=+2, dy= 0
  #   b (down-left)  dx=-1, dy=+1
  #   n (down-right) dx=+1, dy=+1
  #
  # h stops the walk. During movement input, the empire server recognizes
  # v and m to mean "view" and "map"; these are non-movement and skipped.
  module Directions
    OFFSETS = {
      "y" => [ -1, -1 ],
      "u" => [ 1, -1 ],
      "g" => [ -2,  0 ],
      "j" => [ 2,  0 ],
      "b" => [ -1,  1 ],
      "n" => [ 1,  1 ]
    }.freeze

    MOVEMENT_LETTERS = OFFSETS.keys.freeze

    # A coordinate brought into the range Empire prints for a world `size`
    # sectors across: -size/2 up to size/2 - 1. Empire's world wraps, so
    # stepping off one edge comes in at the other. A nil size leaves the
    # coordinate as it is.
    def self.wrap(value, size)
      return value unless size

      half = size / 2
      ((value + half) % size) - half
    end

    # Walk a route string from a starting coordinate, returning the list
    # of [x, y] sectors the route passes through (including the origin).
    # Non-movement letters (h, v, m) are skipped: h stops the walk, v and
    # m are ignored. With world_x and world_y, each step wraps around the
    # world's edge as Empire's does; without them the coordinates are
    # unbounded.
    def self.walk(start_x, start_y, route, world_x: nil, world_y: nil)
      points = [ [ start_x, start_y ] ]
      x = start_x
      y = start_y

      route.to_s.downcase.each_char do |ch|
        break if ch == "h"
        offset = OFFSETS[ch]
        next unless offset

        x = wrap(x + offset[0], world_x)
        y = wrap(y + offset[1], world_y)
        points << [ x, y ]
      end

      points
    end
  end
end
