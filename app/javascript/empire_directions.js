// Empire's six movement directions, from src/lib/global/dir.c's diroff[].
// The grid is hexagonal: horizontal moves change x by 2, diagonal moves
// change x by 1 and y by 1. Only sectors where x+y is even exist.
//
//   y (up-left)   dx=-1, dy=-1
//   u (up-right)  dx=+1, dy=-1
//   g (left)      dx=-2, dy=0
//   j (right)     dx=+2, dy=0
//   b (down-left) dx=-1, dy=+1
//   n (down-right) dx=+1, dy=+1
//
// h ends movement; v views; m maps. These three are not movement and are
// not in the table.
export const DIRECTIONS = {
  y: { dx: -1, dy: -1 },
  u: { dx:  1, dy: -1 },
  g: { dx: -2, dy:  0 },
  j: { dx:  2, dy:  0 },
  b: { dx: -1, dy:  1 },
  n: { dx:  1, dy:  1 }
}

// Walk a route string from a starting coordinate, returning the list of
// sectors the route passes through (including the origin). Non-movement
// letters (h, v, m) are skipped: h stops the walk, v and m are ignored
// and the walk continues.
export function walkRoute(startX, startY, route) {
  const points = [{ x: startX, y: startY }]
  let x = startX
  let y = startY

  for (const ch of route.toLowerCase()) {
    if (ch === "h") break
    const dir = DIRECTIONS[ch]
    if (!dir) continue
    x += dir.dx
    y += dir.dy
    points.push({ x, y })
  }

  return points
}

// Parse coordinate tokens (like "2,3" or "-5,0") from a text string.
// Returns an array of { x, y, start, end } where start/end are character
// offsets into the original string.
export function parseCoordinates(text) {
  const coords = []
  const re = /(-?\d+)\s*,\s*(-?\d+)/g
  let match
  while ((match = re.exec(text)) !== null) {
    coords.push({
      x: parseInt(match[1], 10),
      y: parseInt(match[2], 10),
      start: match.index,
      end: match.index + match[0].length
    })
  }
  return coords
}

// Sectors a commodity route can never enter: their movement cost in
// src/lib/global/sect.config (mob0) is -1, which move_ground reads as
// prohibited terrain. Mountains are passable, just expensive.
const IMPASSABLE = { ".": "sea", "s": "a sanctuary", "\\": "wasteland" }

// The commands whose routes move_ground (src/lib/subs/move.c) walks, and so
// the only ones checked here. navigate, march and the plane commands follow
// other rules.
const COMMODITY_ROUTE_COMMANDS = ["move", "test", "explore"]

// The first step of a route the server would refuse, as { index, reason },
// or null if every step is allowed or the map cannot tell. `points` is
// walkRoute's output; `command` is the full command name; `sectorAt(x, y)`
// returns { terrain, owned } for a sector the map shows, or null.
//
// move and test enter only sectors the player owns. explore may also pass
// through unowned sectors (the server refuses one that another country has
// people in, which the map does not show), so only terrain is checked there.
// A sector the map does not show ends the check: the server decides.
export function routeBlock(points, command, sectorAt) {
  if (!COMMODITY_ROUTE_COMMANDS.includes(command)) return null

  for (let i = 1; i < points.length; i++) {
    const { x, y } = points[i]
    const sector = sectorAt(x, y)
    if (!sector) return null

    const where = `${x},${y}`
    const terrain = IMPASSABLE[sector.terrain]
    if (terrain) return { index: i, reason: `${where} is ${terrain}, which nothing can move into` }
    if (!sector.owned && command !== "explore") {
      return { index: i, reason: `${where} isn't yours, and ${command} only enters your own sectors (explore claims new ones)` }
    }
  }
  return null
}
