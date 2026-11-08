// Sea routes for a clicked `navigate` destination (R-130), worked out in the
// browser from the player's own map. This is a trial that goes against D-46
// (Rails doesn't compute paths): Empire can't be asked for a sea route
// without moving the ships, so D-78 tries computing one here. Everything
// about it lives in this module and its one caller, so it can be taken out
// cleanly; typed direction letters drawing their arrow don't depend on it.

import { DIRECTIONS } from "empire_directions"

// Whether a ship may sail into a sector, following Empire's own route
// finder for `navigate` (`cost_sail` in src/lib/common/pathfind.c).
// `sector` is the map's view of it ({ terrain, owned, sector }) or null for
// a sector the map shows nothing in.
//
// A sector the player owns goes by its type's navigation rule from
// `sect-chr` (the cell's `nav`): sea always, a harbor at 2% efficiency or
// more, a bridge span at 60% or more; never land, and never a canal, which
// `cost_sail` treats as impassable. Any other sector may be entered only if
// the player's map shows it as sea or shows nothing there: Empire counts an
// unknown sector as open water. `cost_sail` also lets a ship through an
// ally's harbor; the map doesn't show alliances, so a route never uses one.
export function sailable(sector) {
  if (!sector) return true
  if (sector.owned) {
    const figures = sector.sector || {}
    switch (figures.nav) {
      case "sea": return true
      case "harbor": return (figures.effic ?? 0) >= 2
      case "bridge": return (figures.effic ?? 0) >= 60
      default: return false
    }
  }
  return sector.terrain === "."
}

// The fewest-steps route from `from` to `to` through sectors `canEnter(x, y)`
// allows, as direction letters ending in "h", or null when there is none. A
// ship's mobility cost doesn't depend on the sector it enters
// (`shp_mobcost`), so the fewest steps are also the cheapest. Only sectors
// within `bounds` ({ minX, maxX, minY, maxY }, the sectors the map draws) are
// tried, so a route never goes around the wrapped edge of the world. Empire
// may pick a different route of the same length.
export function seaRoute(from, to, canEnter, bounds) {
  if (from.x === to.x && from.y === to.y) return null
  if (!canEnter(to.x, to.y)) return null

  const key = (x, y) => `${x},${y}`
  const inBounds = (x, y) => x >= bounds.minX && x <= bounds.maxX && y >= bounds.minY && y <= bounds.maxY
  const cameFrom = new Map([[key(from.x, from.y), null]])
  const queue = [from]
  while (queue.length > 0) {
    const here = queue.shift()
    for (const [letter, { dx, dy }] of Object.entries(DIRECTIONS)) {
      const x = here.x + dx
      const y = here.y + dy
      const next = key(x, y)
      if (cameFrom.has(next) || !inBounds(x, y) || !canEnter(x, y)) continue
      cameFrom.set(next, { from: key(here.x, here.y), letter })
      if (x === to.x && y === to.y) return lettersTo(cameFrom, next) + "h"
      queue.push({ x, y })
    }
  }
  return null
}

function lettersTo(cameFrom, end) {
  const letters = []
  let step = cameFrom.get(end)
  while (step) {
    letters.push(step.letter)
    step = cameFrom.get(step.from)
  }
  return letters.reverse().join("")
}
