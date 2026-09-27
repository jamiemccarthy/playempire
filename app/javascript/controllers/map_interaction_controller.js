import { Controller } from "@hotwired/stimulus"
import { DIRECTIONS, walkRoute, parseCoordinates } from "empire_directions"

// Wires the map and the command line together. Three behaviours:
//
// 1. Coordinate highlighting: as the player types x,y tokens into the
//    command input, the matching map cells light up.
// 2. Route drawing: if the player types direction letters (y u g j b n),
//    an SVG polyline traces the path over the map from the last typed
//    coordinate.
// 3. Click-to-fill: clicking a map cell inserts its coordinate into the
//    command input at the current argument position, but only when the
//    current argument is a sector-coordinate type (SECT, DESTINATION,
//    etc.) — derived from the command help endpoint, not hardcoded per
//    command.
//
// The controller lives on the map's container (outside the turbo-frame
// that reloads the map), so the SVG overlay and click handlers survive
// pane refreshes. On each frame reload, the controller re-scans for map
// cells and redraws any active highlight/path.
export default class extends Controller {
  static values = {
    helpUrl: String
  }

  connect() {
    this.asking = false
    this.highlightedCells = []
    this.svgOverlay = null
    this.currentArgType = null
    this.lastHelpText = ""

    this.onInput = this.onInput.bind(this)
    this.onAsking = this.onAsking.bind(this)
    this.onClick = this.onClick.bind(this)
    this.onFrameLoad = this.onFrameLoad.bind(this)

    document.addEventListener("command:input", this.onInput)
    document.addEventListener("command:asking", this.onAsking)
    this.element.addEventListener("click", this.onClick)

    // Re-attach highlight and path after the map turbo-frame reloads.
    const frame = this.element.querySelector("turbo-frame[id='map-pane']")
    if (frame) frame.addEventListener("turbo:frame-load", this.onFrameLoad)
  }

  disconnect() {
    document.removeEventListener("command:input", this.onInput)
    document.removeEventListener("command:asking", this.onAsking)
    this.element.removeEventListener("click", this.onClick)
    const frame = this.element.querySelector("turbo-frame[id='map-pane']")
    if (frame) frame.removeEventListener("turbo:frame-load", this.onFrameLoad)
    this.clearHighlight()
    this.removeSvg()
  }

  onAsking(event) {
    this.asking = event.detail.asking
    if (this.asking) {
      this.clearHighlight()
      this.removeSvg()
    }
  }

  onInput(event) {
    if (this.asking) return

    const text = event.detail.text
    this.update(text, { follow: true })
  }

  onFrameLoad() {
    // After the map reloads, re-apply any active highlight or path.
    if (this.lastText) this.update(this.lastText)
  }

  // follow: scroll the pane to keep the route's end in sight. Only typing
  // asks for it; a pane refresh redraws in place, so a player who has
  // scrolled away to look at something is not pulled back every few seconds.
  update(text, { follow = false } = {}) {
    this.lastText = text
    this.clearHighlight()
    this.removeSvg()

    if (!text || !text.trim()) {
      this.currentArgType = null
      return
    }

    // Fetch the current argument type so click-to-fill knows whether
    // a click should insert a coordinate.
    this.fetchArgType(text)

    // Highlight typed coordinate tokens.
    const coords = parseCoordinates(text)
    if (coords.length > 0) {
      this.highlightCoordinates(coords)
    }

    // Draw a route if direction letters are present after the last
    // coordinate (or from the origin if the command provides one).
    this.drawRouteIfPresent(text, coords, follow)
  }

  // ── Coordinate highlighting ───────────────────────────────────────────

  highlightCoordinates(coords) {
    const cells = this.mapCells()
    for (const cell of cells) {
      const cx = parseInt(cell.dataset.x, 10)
      const cy = parseInt(cell.dataset.y, 10)
      const match = coords.some(c => c.x === cx && c.y === cy)
      if (match) {
        cell.classList.add("pe-map__cell--highlight")
        this.highlightedCells.push(cell)
      }
    }
  }

  clearHighlight() {
    for (const cell of this.highlightedCells) {
      cell.classList.remove("pe-map__cell--highlight")
    }
    this.highlightedCells = []
  }

  // ── Route drawing ─────────────────────────────────────────────────────

  drawRouteIfPresent(text, coords, follow) {
    // Find direction letters after the last coordinate, or after the
    // command name if no coordinate was typed yet.
    let origin = null
    let routeStart = 0

    if (coords.length > 0) {
      const last = coords[coords.length - 1]
      origin = { x: last.x, y: last.y }
      routeStart = last.end
    }

    const routePart = text.slice(routeStart)
    const routeLetters = routePart.match(/[yugjbnh]+/i)
    if (!routeLetters || routeLetters[0].length === 0) return
    if (!origin) return

    const points = walkRoute(origin.x, origin.y, routeLetters[0])
    if (points.length < 2) return

    this.drawPath(points)
    if (follow) this.keepInView(points)
  }

  // Scrolls the map pane just far enough to keep the route's far end at
  // least two map cells inside the pane's visible edges, so a route typed
  // toward an edge stays in sight. The overlay sits in the pane's scrolled
  // content, so it moves with the map.
  keepInView(points) {
    const cell = points.map(p => this.cellAt(p.x, p.y)).filter(Boolean).pop()
    if (!cell) return

    const host = this.element
    const cellRect = cell.getBoundingClientRect()
    const hostRect = host.getBoundingClientRect()
    const top = cellRect.top - hostRect.top - host.clientTop
    const left = cellRect.left - hostRect.left - host.clientLeft

    const dy = this.distanceOutside(top, cellRect.height, host.clientHeight, cellRect.height * 2)
    const dx = this.distanceOutside(left, cellRect.width, host.clientWidth, cellRect.width * 2)
    if (dx || dy) host.scrollBy(dx, dy)
  }

  // How far a cell at `start` (of length `size`) sits past the band `margin`
  // in from each end of a visible length `visible`: negative before the
  // band, positive after it, 0 inside it.
  distanceOutside(start, size, visible, margin) {
    if (start < margin) return start - margin
    const end = start + size
    if (end > visible - margin) return end - (visible - margin)
    return 0
  }

  drawPath(points) {
    const table = this.element.querySelector("table.pe-map")
    if (!table) return

    this.removeSvg()

    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg")
    svg.classList.add("pe-map__path")
    svg.setAttribute("fill", "none")

    // The overlay is positioned inside this.element, which is the map's
    // scroll container, so it scrolls with the map and its offsets are in
    // the container's content coordinates: the on-screen gap to the table
    // plus however far the container is scrolled. Points inside the overlay
    // are relative to the table, whose top-left corner the overlay sits on.
    const tableRect = table.getBoundingClientRect()
    const hostRect = this.element.getBoundingClientRect()
    const offsetX = tableRect.left - hostRect.left - this.element.clientLeft + this.element.scrollLeft
    const offsetY = tableRect.top - hostRect.top - this.element.clientTop + this.element.scrollTop

    svg.style.position = "absolute"
    svg.style.left = `${offsetX}px`
    svg.style.top = `${offsetY}px`
    svg.style.width = `${tableRect.width}px`
    svg.style.height = `${tableRect.height}px`
    svg.style.pointerEvents = "none"

    const cellPoints = points.map(p => this.cellCenter(p.x, p.y)).filter(Boolean)
    if (cellPoints.length < 2) return

    const polyline = document.createElementNS("http://www.w3.org/2000/svg", "polyline")
    const pts = cellPoints.map(p => `${p.x - tableRect.left},${p.y - tableRect.top}`).join(" ")
    polyline.setAttribute("points", pts)
    polyline.setAttribute("stroke", "var(--pe-text-accent)")
    polyline.setAttribute("stroke-width", "2")
    polyline.setAttribute("stroke-linecap", "round")
    polyline.setAttribute("stroke-linejoin", "round")
    polyline.setAttribute("opacity", "0.7")
    svg.appendChild(polyline)

    // Arrowhead at the last point.
    const last = cellPoints[cellPoints.length - 1]
    const prev = cellPoints[cellPoints.length - 2]
    if (last && prev) {
      const dx = last.x - prev.x
      const dy = last.y - prev.y
      const angle = Math.atan2(dy, dx)
      const size = 6
      const a1 = angle - Math.PI / 6
      const a2 = angle + Math.PI / 6
      const lx = last.x - tableRect.left
      const ly = last.y - tableRect.top
      const arrow = document.createElementNS("http://www.w3.org/2000/svg", "polygon")
      arrow.setAttribute("points",
        `${lx},${ly} ${lx - size * Math.cos(a1)},${ly - size * Math.sin(a1)} ${lx - size * Math.cos(a2)},${ly - size * Math.sin(a2)}`)
      arrow.setAttribute("fill", "var(--pe-text-accent)")
      arrow.setAttribute("opacity", "0.7")
      svg.appendChild(arrow)
    }

    this.element.style.position = "relative"
    this.element.appendChild(svg)
    this.svgOverlay = svg
  }

  cellAt(x, y) {
    return this.element.querySelector(`td[data-x="${x}"][data-y="${y}"]`)
  }

  cellCenter(x, y) {
    const cell = this.cellAt(x, y)
    if (!cell) return null
    const rect = cell.getBoundingClientRect()
    return { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 }
  }

  removeSvg() {
    if (this.svgOverlay) {
      this.svgOverlay.remove()
      this.svgOverlay = null
    }
  }

  // ── Click-to-fill ─────────────────────────────────────────────────────

  onClick(event) {
    if (this.asking) return

    const cell = event.target.closest("td[data-x]")
    if (!cell) return

    // Only fill if the current argument is a coordinate type.
    if (!this.acceptsCoordinate()) return

    const x = cell.dataset.x
    const y = cell.dataset.y
    const coord = `${x},${y}`

    const input = document.querySelector("#command_line")
    if (!input) return

    const text = input.value
    const coords = parseCoordinates(text)

    if (coords.length === 0) {
      // No coordinate typed yet. A word with no space after it is the sector
      // being typed (the help endpoint made it current), so the click
      // replaces it; otherwise the coordinate goes after the last space.
      const base = /\s$/.test(text) || text === "" ? text : text.replace(/\S+$/, "")
      input.value = base + coord + " "
    } else {
      // Replace the last coordinate (the one the cursor is likely on).
      const last = coords[coords.length - 1]
      input.value = text.slice(0, last.start) + coord + text.slice(last.end)
    }

    input.focus()
    // Trigger the input event so the help pane and highlight update.
    input.dispatchEvent(new Event("input", { bubbles: true }))
  }

  // Whether the current argument accepts a sector coordinate, derived
  // from the command table via the help endpoint. The endpoint returns
  // the argument type and name; this normalizes the name and checks
  // against the known coordinate types (Y5).
  acceptsCoordinate() {
    if (!this.currentArgType) return false
    const name = this.currentArgType.toUpperCase()
    const base = name.replace(/^.*-/, "").replace(/\?$/, "")
    return ["SECT", "SECTS", "SECTOR", "DESTINATION", "DEST", "DISTSECT"].includes(base)
  }

  async fetchArgType(text) {
    // Debounce: only fetch if the text changed since last fetch.
    if (text === this.lastHelpText) return
    this.lastHelpText = text

    const url = new URL(this.helpUrlValue, window.location.origin)
    url.searchParams.set("input", text)

    try {
      const response = await fetch(url, { headers: { "Accept": "application/json" } })
      const data = await response.json()

      if (!data || data.error || data.info) {
        this.currentArgType = null
        return
      }

      const current = (data.arguments || []).find(a => a.current)
      this.currentArgType = current ? (current.type === "choice" && current.alternatives
        ? current.alternatives.join("|")
        : current.name) : null
    } catch {
      this.currentArgType = null
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────

  mapCells() {
    return Array.from(this.element.querySelectorAll("td[data-x]"))
  }
}
