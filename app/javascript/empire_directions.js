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
