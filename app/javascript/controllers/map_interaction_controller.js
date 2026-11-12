import { Controller } from "@hotwired/stimulus"
import { DIRECTIONS, walkRoute, parseCoordinates, routeBlock, stepBetween } from "empire_directions"
import { routeMobility } from "empire_mobility"
import { pageCommandHelp } from "command_line_help"
import { sailable, seaRoute } from "sea_route"

// Wires the map and the command line together. Three behaviours:
//
// 1. Coordinate highlighting: as the player types x,y tokens into the
//    command input, the matching map cells light up.
// 2. Route drawing: if the player types direction letters (y u g j b n)
//    as the command's path argument, an SVG polyline traces the path over
//    the map from the last typed coordinate. The same letters anywhere else
//    (`designate 0,-2 g`, a gold mine) are not a route.
// 3. Click-to-fill: clicking a map cell inserts its coordinate into the
//    command input at the current argument position, but only when the
//    current argument is a sector-coordinate type (SECT, DESTINATION,
//    etc.) — derived from the command help endpoint, not hardcoded per
//    command.
// 4. Linked coordinates: a coordinate button in the transcript (which lives
//    outside this element) scrolls the map to that sector and then does what
//    a click on its cell does. A document-level click listener catches it,
//    since the transcript and the map share no ancestor but the page.
//
// 5. Sector inspector: a click on a cell (or coordinate link) selects it,
//    unless that click is filling a sector argument into the command, in which
//    case it only fills; a second click on the selected cell clears it. The
//    inspector panel (maps/_inspector.html.erb, always on the page beside the
//    map, outside the reloading frame) shows the figures the selected cell
//    already carries when the player owns it (only its coordinates, and
//    "In sight" if it is, otherwise), and its Designate button prefills a
//    command for the sector through command#prefill.
//
// 6. Map layers: a row of buttons colours each owned cell by one figure from
//    its data-sector (efficiency, mobility, civilians, military, food), or by
//    none, with no request; or, for Distribution, draws the player's
//    distribution routes, asked for once each time it is chosen.
// 7. Units on the map: the player's ships, planes and land units are drawn as
//    corner markers in their cells, read from the Nation pane's rows (the
//    same xdump data, so no extra Empire call). A unit's location link in that
//    pane also highlights its marker.
// 8. Map navigation: zoom and "Show capital" change only the
//    view, in the browser.
//
// The controller lives on the map's container (outside the turbo-frame
// that reloads the map), so the SVG overlay and click handlers survive
// pane refreshes. On each frame reload, the controller re-scans for map
// cells and redraws any active highlight/path.
export default class extends Controller {
  static targets = ["layerButton"]
  static values = {
    routePreviewUrl: String,
    distributionUrl: String,
    // The world's size in sectors (Game#world_x, #world_y), so a route can
    // wrap around its edges as Empire's does.
    worldX: Number,
    worldY: Number
  }

  static ZOOM_STEPS = [0.6, 0.8, 1, 1.25, 1.5, 2, 3]
  static LAYER_STORAGE_KEY = "pe-map-layer"
  static UNIT_KINDS = { ships: "ship", planes: "plane", land: "land unit" }
  // Argument names (after acceptsCoordinate strips any role) that take a
  // sector coordinate.
  static SECTOR_ARGUMENTS = ["SECT", "SECTS", "SECTOR", "DESTINATION", "DEST", "DISTSECT"]

  connect() {
    this.asking = false
    this.highlightedCells = []
    this.svgOverlay = null
    this.currentArgType = null
    this.selected = null
    this.card = this.element.closest(".pe-shell__map")?.querySelector(".pe-inspector") || null
    this.lastHelpText = ""
    this.zoomIndex = 2
    this.selectedUnit = null
    // Each sector's units, keyed "x,y", from the Nation pane (SectorUnits).
    this.sectorUnits = {}
    // The full name of the command being typed, from the help endpoint. The
    // route check applies different rules per command.
    this.routeCommand = null
    // Which of that command's arguments is a path (<PATH|DESTINATION>), by
    // position, or null for a command with none.
    this.pathArgIndex = null

    this.onInput = this.onInput.bind(this)
    this.onAsking = this.onAsking.bind(this)
    this.onClick = this.onClick.bind(this)
    this.onFrameLoad = this.onFrameLoad.bind(this)
    this.onNationLoad = this.onNationLoad.bind(this)
    this.onUnitLink = this.onUnitLink.bind(this)
    this.onDragStart = this.onDragStart.bind(this)
    this.onDragMove = this.onDragMove.bind(this)
    this.onDragEnd = this.onDragEnd.bind(this)
    this.suppressDragClick = this.suppressDragClick.bind(this)

    document.addEventListener("turbo:frame-load", this.onNationLoad)
    document.addEventListener("click", this.onUnitLink)
    this.element.addEventListener("pointerdown", this.onDragStart)
    this.element.addEventListener("click", this.suppressDragClick, true)
    document.addEventListener("command:input", this.onInput)
    document.addEventListener("command:asking", this.onAsking)
    this.element.addEventListener("click", this.onClick)
    this.onCoordinateLink = this.onCoordinateLink.bind(this)
    document.addEventListener("click", this.onCoordinateLink)

    // Re-attach highlight and path after the map turbo-frame reloads.
    const frame = this.element.querySelector("turbo-frame[id='map-pane']")
    if (frame) frame.addEventListener("turbo:frame-load", this.onFrameLoad)

    this.restoreLayer()
    this.applyView()
    this.showClickMode()
  }

  disconnect() {
    document.removeEventListener("turbo:frame-load", this.onNationLoad)
    document.removeEventListener("click", this.onUnitLink)
    this.element.removeEventListener("pointerdown", this.onDragStart)
    this.element.removeEventListener("click", this.suppressDragClick, true)
    this.onDragEnd()
    document.removeEventListener("command:input", this.onInput)
    document.removeEventListener("command:asking", this.onAsking)
    this.element.removeEventListener("click", this.onClick)
    document.removeEventListener("click", this.onCoordinateLink)
    const frame = this.element.querySelector("turbo-frame[id='map-pane']")
    if (frame) frame.removeEventListener("turbo:frame-load", this.onFrameLoad)
    this.clearHighlight()
    this.removeSvg()
    this.distributionOverlay?.remove()
  }

  onAsking(event) {
    this.asking = event.detail.asking
    this.updateCardButtons()
    this.showClickMode()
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
    // After the map reloads, re-apply the selection, any highlight and path.
    this.applyLayer()
    this.drawUnits()
    this.applySelection()
    if (this.lastText) this.update(this.lastText)
  }

  // follow: scroll the pane to keep the route's end in sight. Only typing
  // asks for it; a pane refresh redraws in place, so a player who has
  // scrolled away to look at something is not pulled back every few seconds.
  update(text, { follow = false } = {}) {
    // A redraw of the same text (a map reload, a zoom) keeps whether it was
    // typed, so a route first drawn once the help reply lands still follows.
    if (follow || text !== this.lastText) this.lastFollow = follow
    this.lastText = text
    this.clearHighlight()
    this.removeSvg()

    if (!text || !text.trim()) {
      this.currentArgType = null
      this.showClickMode()
      this.announceRoute(text, null)
      return
    }

    // Work out the current argument type so click-to-fill knows whether
    // a click should insert a coordinate.
    this.updateArgType(text)

    // Highlight typed coordinate tokens.
    const coords = parseCoordinates(text)
    if (coords.length > 0) {
      this.highlightCoordinates(coords)
    }

    // Draw a route if direction letters are present after the last
    // coordinate (or from the origin if the command provides one).
    const route = this.drawRouteIfPresent(text, coords, follow)
    this.announceRoute(text, route)
  }

  // Tells the command help pane whether the typed route has a step the server
  // would refuse, so it can mark the route argument the way it marks any
  // other bad argument, and what the route will cost in mobility. Sent for
  // every change, so a fixed route clears it.
  announceRoute(text, route) {
    const block = route?.block
    const mobility = route?.mobility
    document.dispatchEvent(new CustomEvent("map:route", {
      detail: {
        text,
        problem: block ? block.reason : null,
        // A route with a refused step costs nothing, since it won't be taken
        // as typed.
        mobility: mobility && !block
          ? { cost: mobility.cost, available: mobility.mobility, from: mobility.from, partial: mobility.partial }
          : null
      }
    }))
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
    // The route is the word in the path argument's place, starting from the
    // last coordinate typed before it.
    const route = this.routeWord(text)
    if (!route) return null
    const before = coords.filter(c => c.end <= route.start)
    const last = before[before.length - 1]
    // `navigate 12 yyg` names ships rather than a sector: the route starts
    // at the flagship's.
    const origin = last ? { x: last.x, y: last.y } : this.navigateOrigin(text)
    if (!origin) return null

    const points = walkRoute(origin.x, origin.y, route.letters, this.world())
    if (points.length < 2) return null

    const sectorAt = (x, y) => this.sectorAt(x, y)
    let block = routeBlock(points, this.routeCommand, sectorAt)
    const mobility = this.routeMobility(text, origin, points, block, sectorAt)
    if (mobility?.block) block = mobility.block
    this.drawPath(points, block)
    if (follow) this.keepInView(points)
    return { block, mobility }
  }

  // The typed word in the path argument's position, when it is all direction
  // letters, with where it starts in the text. Words are matched to
  // arguments by position, as the help endpoint and the server match them.
  routeWord(text) {
    if (this.pathArgIndex === null) return null
    const word = [...text.matchAll(/\S+/g)][this.pathArgIndex + 1]
    if (!word || !/^[yugjbnh]+$/i.test(word[0])) return null
    return { letters: word[0], start: word.index }
  }

  // The mobility estimate for a commodity route typed in full on the command
  // line (`move ITEM SECT NUM PATH`; test and explore take the same order),
  // with the route starting at the typed sector. Null for anything else.
  routeMobility(text, origin, points, block, sectorAt) {
    if (!["move", "test", "explore"].includes(this.routeCommand)) return null

    const words = text.trim().split(/\s+/)
    const start = words[2]?.match(/^(-?\d+),(-?\d+)$/)
    if (!start || Number(start[1]) !== origin.x || Number(start[2]) !== origin.y) return null
    // Empire reads the item by its first letter and the amount with atoi.
    const amount = parseInt(words[3], 10)
    if (!words[1] || Number.isNaN(amount)) return null

    return routeMobility({
      points, command: this.routeCommand, item: words[1][0], amount,
      stopAt: block ? block.index : null, sectorAt
    })
  }

  // What the route check needs to know about a sector, read off the map cell:
  // its terrain letter, whether the player owns it, and for an owned sector
  // the figures the mobility estimate uses (maps_helper.rb,
  // map_cell_sector_json). Null for a sector the map has no cell for, or
  // shows nothing in.
  sectorAt(x, y) {
    const cell = this.cellAt(x, y)
    const terrain = cell?.textContent.trim()
    if (!terrain) return null
    let sector = null
    try {
      sector = cell.dataset.sector ? JSON.parse(cell.dataset.sector) : null
    } catch {
      sector = null
    }
    return { terrain, owned: cell.classList.contains("pe-map__cell--own"), sector }
  }

  // Scrolls the map pane just far enough to keep the route's far end at
  // least two map cells inside the pane's visible edges, so a route typed
  // toward an edge stays in sight. The overlay sits in the pane's scrolled
  // content, so it moves with the map.
  keepInView(points) {
    const cell = points.map(p => this.cellAt(p.x, p.y)).filter(Boolean).pop()
    if (!cell) return

    const cellRect = cell.getBoundingClientRect()
    for (const axis of ["x", "y"]) {
      const host = this.scrollerFor(axis)
      if (!host) continue
      const hostRect = host.getBoundingClientRect()
      const start = axis === "x"
        ? cellRect.left - hostRect.left - host.clientLeft
        : cellRect.top - hostRect.top - host.clientTop
      const size = axis === "x" ? cellRect.width : cellRect.height
      const visible = axis === "x" ? host.clientWidth : host.clientHeight
      const distance = this.distanceOutside(start, size, visible, size * 2)
      if (distance) this.setScroll(host, axis, this.axisState(host, axis).position + distance)
    }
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

  // An SVG laid over the map, appended to the map table's container, and a
  // function turning a viewport point into the overlay's own coordinates.
  // Null when the map has no table yet.
  //
  // The overlay is positioned inside the table's own container, so it
  // scrolls with the map whichever way the map scrolls, and its offsets are
  // in the container's content coordinates: the on-screen gap to the table
  // plus however far the container is scrolled. Points inside the overlay
  // are relative to the table, whose top-left corner the overlay sits on.
  overlay(className) {
    const table = this.element.querySelector("table.pe-map")
    if (!table) return null

    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg")
    svg.classList.add(className)
    svg.setAttribute("fill", "none")

    const host = table.parentElement
    const tableRect = table.getBoundingClientRect()
    const hostRect = host.getBoundingClientRect()
    const offsetX = tableRect.left - hostRect.left - host.clientLeft + host.scrollLeft
    const offsetY = tableRect.top - hostRect.top - host.clientTop + host.scrollTop

    svg.style.position = "absolute"
    svg.style.left = `${offsetX}px`
    svg.style.top = `${offsetY}px`
    svg.style.width = `${tableRect.width}px`
    svg.style.height = `${tableRect.height}px`
    svg.style.pointerEvents = "none"
    // A step across the world's edge is drawn half a step past the map.
    svg.style.overflow = "visible"
    host.style.position = "relative"
    host.appendChild(svg)
    return { svg, toLocal: point => ({ x: point.x - tableRect.left, y: point.y - tableRect.top }) }
  }

  // An arrowhead of `size` on the last of `centers`, and the line's points
  // with the last pulled back to the arrowhead's base, so the line's dots
  // don't show through it. The caller colors the head.
  arrow(centers, size) {
    const last = centers[centers.length - 1]
    const prev = centers[centers.length - 2]
    const dx = last.x - prev.x
    const dy = last.y - prev.y
    const angle = Math.atan2(dy, dx)
    const a1 = angle - Math.PI / 6
    const a2 = angle + Math.PI / 6
    const pullBack = Math.min(size * Math.cos(Math.PI / 6), Math.hypot(dx, dy))
    const line = [ ...centers.slice(0, -1), { x: last.x - pullBack * Math.cos(angle), y: last.y - pullBack * Math.sin(angle) } ]
    const head = document.createElementNS("http://www.w3.org/2000/svg", "polygon")
    head.setAttribute("points",
      `${last.x},${last.y} ${last.x - size * Math.cos(a1)},${last.y - size * Math.sin(a1)} ${last.x - size * Math.cos(a2)},${last.y - size * Math.sin(a2)}`)
    head.setAttribute("opacity", "0.7")
    return { line, head }
  }

  drawPath(points, block = null) {
    this.removeSvg()

    const overlay = this.overlay("pe-map__path")
    if (!overlay) return
    const { svg, toLocal } = overlay
    const pieces = this.routePieces(points, toLocal)
    if (pieces.length === 0) {
      svg.remove()
      return
    }

    // The route is dotted in the accent color. A blocked route is drawn in two
    // parts: the steps the server would take, dotted, and from the refused step
    // on, dashed in the danger color, with a cross on the refused sector. Dots,
    // dashes and the cross carry the meaning for anyone who cannot tell the two
    // colors apart. A line into an entry belongs to that entry's step.
    const blockedAt = block ? block.index : null
    const refused = entry => blockedAt !== null && entry.index >= blockedAt
    const last = pieces[pieces.length - 1]
    const { line: lastLine, head: arrow } = this.arrow(last, 14)
    pieces[pieces.length - 1] = lastLine.map((p, i) => ({ ...p, index: last[i].index }))

    for (const piece of pieces) {
      const firstRefused = piece.findIndex(refused)
      const blocked = firstRefused === -1 ? [] : piece.slice(Math.max(0, firstRefused - 1))
      const dotted = firstRefused === -1 ? piece : piece.slice(0, firstRefused)
      if (dotted.length >= 2) svg.appendChild(this.routeLine(dotted, "var(--pe-text-accent)", "pe-map__route", { width: 3, dashes: "0 7" }))
      if (blocked.length >= 2) svg.appendChild(this.routeLine(blocked, "var(--pe-status-danger)", "pe-map__route--blocked", { width: 2, dashes: "4 3" }))
    }

    if (blockedAt !== null && pieces.some(piece => piece.some(entry => entry.index === blockedAt))) {
      const center = this.cellCenter(points[blockedAt].x, points[blockedAt].y)
      if (center) svg.appendChild(this.cross(toLocal(center)))
    }

    arrow.setAttribute("fill", refused(last[last.length - 1]) ? "var(--pe-status-danger)" : "var(--pe-text-accent)")
    svg.appendChild(arrow)
    this.svgOverlay = svg
  }

  // The route's points as lines to draw, in the overlay's coordinates: one
  // list of { x, y, index } per stretch of the route the map can show, where
  // `index` is the route step the entry belongs to. A step across the world's
  // edge (a point walkRoute marks `crossed`) ends one stretch with half a step
  // leaving the near edge and starts the next with half a step coming in at
  // the far one, rather than a line across the whole map. The route stops at
  // the first sector the map has no cell for, since there is nothing to draw
  // it over; a step across the edge into such a sector keeps its half step
  // leaving, so the line still shows which way the route goes.
  routePieces(points, toLocal) {
    const unit = this.cellSize()
    const pieces = [[]]
    for (const [index, point] of points.entries()) {
      const center = this.cellCenter(point.x, point.y)
      const piece = pieces[pieces.length - 1]
      if (point.crossed && piece.length > 0 && unit) {
        const prev = piece[piece.length - 1]
        const half = { x: point.crossed.dx * unit.width / 2, y: point.crossed.dy * unit.height / 2 }
        piece.push({ x: prev.x + half.x, y: prev.y + half.y, index })
        if (!center) break
        const here = toLocal(center)
        pieces.push([ { x: here.x - half.x, y: here.y - half.y, index }, { x: here.x, y: here.y, index } ])
        continue
      }
      if (!center) break
      const here = toLocal(center)
      piece.push({ x: here.x, y: here.y, index })
    }
    return pieces.filter(piece => piece.length >= 2)
  }

  // The width of one x coordinate and the height of one y coordinate on the
  // map, in pixels: every grid position, sector or gap, is one table cell.
  cellSize() {
    const table = this.element.querySelector("table.pe-map")
    const columns = table?.rows[0]?.cells.length
    if (!columns) return null
    const rect = table.getBoundingClientRect()
    return { width: rect.width / columns, height: rect.height / table.rows.length }
  }

  // A dash of length 0 with round caps draws a dot as wide as the stroke.
  routeLine(centers, stroke, className, { width, dashes }) {
    const polyline = document.createElementNS("http://www.w3.org/2000/svg", "polyline")
    polyline.classList.add(className)
    polyline.setAttribute("points", centers.map(p => `${p.x},${p.y}`).join(" "))
    polyline.setAttribute("stroke", stroke)
    polyline.setAttribute("stroke-width", String(width))
    polyline.setAttribute("stroke-linecap", "round")
    polyline.setAttribute("stroke-linejoin", "round")
    polyline.setAttribute("opacity", "0.7")
    polyline.setAttribute("stroke-dasharray", dashes)
    return polyline
  }

  cross(center) {
    const size = 5
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path")
    path.classList.add("pe-map__route-refused")
    path.setAttribute("d",
      `M${center.x - size},${center.y - size} L${center.x + size},${center.y + size} ` +
      `M${center.x - size},${center.y + size} L${center.x + size},${center.y - size}`)
    path.setAttribute("stroke", "var(--pe-status-danger)")
    path.setAttribute("stroke-width", "2")
    path.setAttribute("stroke-linecap", "round")
    return path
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
    const cell = event.target.closest("td[data-x]")
    if (cell) this.activateCell(cell, { toggle: true })
  }

  // A click on a coordinate in the transcript or the sector table. A sector
  // the map has no cell for (not yet loaded, or not one the player can see)
  // does nothing. From the transcript, the map scrolls to show the cell; from
  // the sector table, which scrolls with the map, nothing moves, so the
  // player stays where they were reading.
  onCoordinateLink(event) {
    const link = event.target.closest("[data-coordinate-x]")
    if (!link) return

    const cell = this.cellAt(link.dataset.coordinateX, link.dataset.coordinateY)
    if (!cell) return

    if (!this.element.contains(link)) cell.scrollIntoView({ block: "nearest", inline: "nearest" })
    this.activateCell(cell)
  }

  // What choosing a cell does, whether the player clicked it or a coordinate
  // link pointed at it. toggle: a click on the cell itself, which clears the
  // selection when the cell is already the selected one.
  activateCell(cell, { toggle = false } = {}) {
    // A click that fills a sector into the command line only fills; it leaves
    // the inspector panel showing what it showed. Any other click selects.
    const destination = this.asking ? null : this.routeDestinationTarget()
    if (!this.clickFills()) this.select(cell, { toggle })
    if (this.asking) return

    // `move`/`explore` with the amount typed: the click names the destination,
    // and Empire's own bestpath supplies the route. `navigate` with the ships
    // typed: the route is worked out here, from the player's own map (D-78).
    if (destination?.sail) {
      this.fillSeaRoute(destination.from, cell, destination.tailStart)
      return
    }
    if (destination) {
      this.previewRoute(destination.from, cell, destination.tailStart)
      return
    }

    // Only fill if the current argument is a coordinate type.
    if (!this.acceptsCoordinate()) return

    const x = cell.dataset.x
    const y = cell.dataset.y
    const coord = `${x},${y}`

    const input = document.querySelector("#command_line")
    if (!input) return

    // A word with no space after it is the sector being typed (the help
    // endpoint made it current), so the click replaces it; otherwise the
    // coordinate goes after the last space, after any sector already typed
    // for an earlier argument (`distribute 0,0 ` then a click → `0,0 2,0`).
    const text = input.value
    const base = /\s$/.test(text) || text === "" ? text : text.replace(/\S+$/, "")
    input.value = base + coord + " "

    input.focus()
    // Trigger the input event so the help pane and highlight update.
    input.dispatchEvent(new Event("input", { bubbles: true }))
  }

  // Whether a click on a cell now would fill the command rather than select
  // the cell for the inspector (the map cell click rule).
  clickFills() {
    if (this.asking) return false
    return Boolean(this.routeDestinationTarget()) || this.acceptsCoordinate()
  }

  // Shows which a click would do: data-map-click="fill" gives the map a
  // crosshair, "select" the pointing hand. Called wherever the inputs to
  // clickFills change.
  showClickMode() {
    this.element.dataset.mapClick = this.clickFills() ? "fill" : "select"
  }

  // When the command line is `move|explore <item> <x,y> <amount>` plus at
  // most a destination or route already typed, returns where the route starts
  // and where the text after the amount begins; otherwise null.
  routeDestinationTarget() {
    if (this.routeCommand === "navigate") return this.navigateDestinationTarget()
    if (!["move", "explore"].includes(this.routeCommand)) return null

    const text = document.querySelector("#command_line")?.value || ""
    const match = /^\s*\S+\s+\S+\s+(-?\d+)\s*,\s*(-?\d+)\s+\d+(?=\s|$)/.exec(text)
    if (!match) return null

    return { from: { x: match[1], y: match[2] }, tailStart: match[0].length }
  }

  // When the command line is `navigate <ships>` plus at most a path already
  // typed, and the route's start can be worked out (navigateOrigin), returns
  // that start and where the text after the ships begins, marked to be routed
  // here (sail); otherwise null.
  navigateDestinationTarget() {
    const text = document.querySelector("#command_line")?.value || ""
    const match = /^\s*\S+\s+\S+(?=\s|$)/.exec(text)
    if (!match) return null
    const from = this.navigateOrigin(text)
    return from ? { from, tailStart: match[0].length, sail: true } : null
  }

  // Where a typed `navigate` starts: the sector given as the ship selection
  // (`navigate 2,0 yy`), or else the flagship's sector. Empire's flagship is
  // the first selected ship that may navigate (`shp_sel` and `shp_may_nav` in
  // src/lib/subs/shpsub.c): the player's own, with a crew, and not held in
  // its sector by land, a canal it can't use, or a harbor or bridge under
  // construction. Ships are worked out for a number, a list like 1/2/3 (in
  // that order) or a fleet letter (in number order), from the Nation pane's
  // rows; anything else, such as a condition, gives null, and so does a
  // selection with no such ship there.
  navigateOrigin(text) {
    if (this.routeCommand !== "navigate") return null
    const selection = text.trim().split(/\s+/)[1]
    if (!selection) return null
    const sector = selection.match(/^(-?\d+),(-?\d+)$/)
    if (sector) return { x: Number(sector[1]), y: Number(sector[2]) }

    const ships = Array.from(document.querySelectorAll("#nation-pane tr[data-unit-kind='ships']")).map(row => ({
      uid: Number(row.dataset.unitUid), fleet: row.dataset.unitFleet, x: Number(row.dataset.unitX),
      y: Number(row.dataset.unitY), crewed: row.dataset.unitCrewed === "true", canal: row.dataset.unitCanal === "true"
    }))
    let selected
    if (/^\d+(\/\d+)*$/.test(selection)) {
      selected = selection.split("/").map(uid => ships.find(ship => ship.uid === Number(uid))).filter(Boolean)
    } else if (/^[A-Za-z]$/.test(selection)) {
      selected = ships.filter(ship => ship.fleet === selection).sort((a, b) => a.uid - b.uid)
    } else {
      return null
    }
    const flagship = selected.find(ship => ship.crewed && !this.shipStuck(ship))
    return flagship ? { x: flagship.x, y: flagship.y } : null
  }

  // Whether a ship can't leave its sector (`shp_check_nav`): only a sector the
  // player owns can hold one, by its type's navigation rule.
  shipStuck(ship) {
    const here = this.sectorAt(ship.x, ship.y)
    if (!here?.owned) return false
    const figures = here.sector || {}
    const effic = figures.effic ?? 0
    switch (figures.nav) {
      case "sea": return false
      case "harbor": return effic < 2
      case "bridge": return effic < 60
      case "canal": return !ship.canal || effic < 2
      default: return true
    }
  }

  // Puts the route from `from` to the clicked cell on the command line after
  // the ships, replacing anything typed there: the direction letters and "h",
  // or the bare coordinate when the map shows no way through.
  fillSeaRoute(from, cell, tailStart) {
    const input = document.querySelector("#command_line")
    if (!input) return

    const to = { x: Number(cell.dataset.x), y: Number(cell.dataset.y) }
    const letters = seaRoute(from, to, (x, y) => sailable(this.sectorAt(x, y)), this.world())
    input.value = `${input.value.slice(0, tailStart)} ${letters || `${to.x},${to.y}`}`
    input.focus()
    input.dispatchEvent(new Event("input", { bubbles: true }))
  }

  // The world's size, for wrapping routes around its edges, or null when the
  // page wasn't given it.
  world() {
    if (!this.worldXValue || !this.worldYValue) return null
    return { width: this.worldXValue, height: this.worldYValue }
  }

  // Asks the server for Empire's bestpath from `from` to the clicked cell and
  // puts the direction letters on the command line after the amount. When no
  // route comes back, the clicked coordinate goes there instead, as a
  // destination for Empire to route when the command runs. An `explore` one
  // step away needs no asking: the route is that step's letter and `h`, which
  // also covers a sector not yet owned, where bestpath has no answer (D-46).
  // A further `explore` asks with `explore`, which also routes into a sector
  // not yet owned. Empire can't route an explore to a coordinate it doesn't
  // own, so with no route the line stays as typed, and the status line says
  // why when Empire found none.
  async previewRoute(from, cell, tailStart) {
    const input = document.querySelector("#command_line")
    if (!input) return

    const typed = input.value
    const explore = this.routeCommand === "explore"
    const step = explore ? stepBetween(from, cell.dataset, this.world()) : null
    if (step) {
      this.fillRoute(input, tailStart, `${step}h`)
      return
    }

    const coord = `${cell.dataset.x},${cell.dataset.y}`
    let replacement = explore && !this.sectorAt(cell.dataset.x, cell.dataset.y)?.owned ? null : coord
    let unreachable = false

    try {
      const token = document.querySelector("meta[name='csrf-token']")?.content
      const response = await fetch(this.routePreviewUrlValue, {
        method: "POST",
        headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": token || "" },
        body: JSON.stringify({
          from_x: from.x, from_y: from.y, to_x: cell.dataset.x, to_y: cell.dataset.y, ...(explore && { explore: true })
        })
      })
      if (response.ok) {
        const data = await response.json()
        if (data && data.path) replacement = data.path
        unreachable = Boolean(data && !data.path && data.unreachable)
      }
    } catch {
      // Keep the coordinate, or the line as typed.
    }

    // The player may have kept typing while Empire answered; their text wins.
    if (input.value !== typed) return

    if (unreachable) {
      this.noteRoute(`Can't explore to ${coord}: no owned path from ${from.x},${from.y} reaches it or a sector next to it.`)
    } else if (replacement) {
      this.noteRoute("")
      this.fillRoute(input, tailStart, replacement)
    }
  }

  // Says on the status line why a click put no route in, or clears what this
  // said before. Anything else on the status line, such as a refusal, stays.
  noteRoute(text) {
    const status = document.getElementById("command-status")
    if (!status) return
    if (text) {
      status.textContent = text
    } else if (this.routeNote && status.textContent === this.routeNote) {
      status.textContent = ""
    }
    this.routeNote = text
  }

  // Puts a route or destination on the command line after the amount,
  // replacing whatever followed it.
  fillRoute(input, tailStart, replacement) {
    input.value = `${input.value.slice(0, tailStart)} ${replacement}`
    input.focus()
    input.dispatchEvent(new Event("input", { bubbles: true }))
  }

  // Whether the current argument accepts a sector coordinate, derived
  // from the command table via the help endpoint. An argument with
  // alternatives (`<DISTSECT|.|h>`, `<SECTS|SHIP>`) accepts one if any
  // alternative does. Each name loses its role, written before a dash or a
  // space (`ap-SECT`, `from-sector`, `op sect`), and a trailing `?`.
  acceptsCoordinate() {
    if (!this.currentArgType) return false
    return this.currentArgType.split("|").some((alternative) => {
      const base = alternative.trim().toUpperCase().replace(/^.*[- ]/, "").replace(/\?$/, "")
      return this.constructor.SECTOR_ARGUMENTS.includes(base)
    })
  }

  // The help for the typed line, worked out in the browser
  // (command_line_help.js), says which argument is being typed.
  updateArgType(text) {
    if (text === this.lastHelpText) return
    this.lastHelpText = text

    const data = pageCommandHelp(text)
    const known = data && !data.error && !data.info && data.command
    this.pathArgIndex = known ? this.pathIndexIn(data.arguments || []) : null
    this.noteCommand(known ? data.command : null)
    if (!known) {
      this.currentArgType = null
    } else {
      const current = (data.arguments || []).find(a => a.current)
      this.currentArgType = current ? (current.type === "choice" && current.alternatives
        ? current.alternatives.join("|")
        : current.name) : null
    }
    this.showClickMode()
  }

  // The position of the argument that takes a path: every command with a
  // route spells it <PATH|DESTINATION>, or <PATH> alone.
  pathIndexIn(args) {
    const index = args.findIndex(a => (a.alternatives || [a.name]).some(name => /(^|-)PATH$/i.test(name)))
    return index === -1 ? null : index
  }

  // The route is drawn before the help endpoint says which command is being
  // typed, so when that answer changes the command, redraw with its rules.
  noteCommand(command) {
    if (command === this.routeCommand) return
    this.routeCommand = command || null
    // A route first drawn here, rather than as it was typed, still follows
    // the typing if the text came from typing.
    if (this.lastText) this.update(this.lastText, { follow: this.lastFollow })
  }

  // ── Sector inspector ──────────────────────────────────────────────────

  select(cell, { toggle = false } = {}) {
    const again = this.selected && this.selected.x === cell.dataset.x && this.selected.y === cell.dataset.y
    this.selected = toggle && again ? null : { x: cell.dataset.x, y: cell.dataset.y }
    this.applySelection()
  }

  // Marks the selected sector's cell (clearing any other) and fills the card.
  // Called on a click and again after each map reload, since the reload
  // replaces the cells.
  applySelection() {
    for (const old of this.element.querySelectorAll(".pe-map__cell--selected")) {
      old.classList.remove("pe-map__cell--selected")
    }
    const cell = this.selected && this.cellAt(this.selected.x, this.selected.y)
    if (cell) cell.classList.add("pe-map__cell--selected")
    this.renderCard(cell)
  }

  // The panel shows any selected sector's coordinates. Its figures and the
  // Designate button only when the player owns it, from the cell's own
  // data-sector (maps_helper.rb, map_cell_sector_json); a sector in sight says
  // only that. Any sector also lists the player's ships there, from the Nation
  // pane (renderUnits). No request is made. With nothing selected it is blank.
  renderCard(cell) {
    if (!this.card) return
    const content = this.card.querySelector("[data-inspector-content]")
    content.hidden = !cell
    if (!cell) return

    const coords = `${cell.dataset.x},${cell.dataset.y}`
    this.card.querySelector("[data-inspector-field='coords']").textContent = coords
    this.renderUnits(this.sectorUnits[coords])
    const sector = cell.classList.contains("pe-map__cell--own") ? this.sectorAt(Number(cell.dataset.x), Number(cell.dataset.y))?.sector : null
    this.card.querySelector("[data-inspector-field='sighted']").hidden = !cell.classList.contains("pe-map__cell--sighted")
    this.card.querySelector("[data-inspector-field='owned']").hidden = !sector
    if (!sector) return

    // [label, value, full name]. Short labels keep two pairs to a row in the
    // panel's width.
    // A designation set while the sector was 5% efficient or more takes
    // effect at the next update; show it beside the current one.
    const designation = cell.textContent.trim()
    const rows = [
      sector.pending_designation
        ? ["Des", `${designation} → ${sector.pending_designation}`, `Designation (becomes ${sector.pending_designation} at the next update)`]
        : ["Des", designation, "Designation"]
    ]
    // The rest, under the same labels and in the same order as the cell's
    // hover (maps_helper.rb, map_cell_stat_groups).
    for (const [label, value, name] of sector.stats || []) rows.push([label, String(value), name])
    const list = this.card.querySelector("[data-inspector-field='stats']")
    list.replaceChildren(...this.statPairs(rows))
    // The designation spelled out on a line of its own under Des: the one it
    // will have, when a change is waiting.
    if (sector.designation_name) {
      const spelled = document.createElement("span")
      spelled.className = "pe-inspector__des-name"
      spelled.textContent = `(${sector.pending_designation ? "→ " : ""}${sector.designation_name})`
      list.querySelector("dd").append(spelled)
    }

    // Where the sector distributes to, if not to itself, and its thresholds
    // above 0 (maps_helper.rb, map_cell_distribution).
    const distribution = sector.distribution || { center: null, thresholds: [] }
    const center = this.card.querySelector("[data-inspector-field='distribution']")
    center.hidden = !distribution.center
    center.textContent = distribution.center ? `Distributes to ${distribution.center}` : ""
    this.card.querySelector("[data-inspector-field='thresholds']").hidden = distribution.thresholds.length === 0
    this.card.querySelector("[data-inspector-field='threshold-stats']")
      .replaceChildren(...this.statPairs(distribution.thresholds.map(([label, value, name]) => [label, String(value), `${name} threshold`])))

    for (const button of this.card.querySelectorAll("[data-inspector-text]")) {
      button.dataset.commandTextParam = button.dataset.inspectorText.replace("%s", coords)
    }
    this.updateCardButtons()
  }

  // [label, value, full name] rows as <dt>/<dd> pairs, the full name on hover.
  statPairs(rows) {
    return rows.flatMap(([label, value, name]) => {
      const dt = document.createElement("dt")
      dt.textContent = label
      if (name) dt.title = name
      const dd = document.createElement("dd")
      dd.textContent = value
      return [dt, dd]
    })
  }

  // The player's ships, planes and land units in the selected sector, grouped
  // by fleet, wing or army (then those in none), as SectorUnits built them:
  // each unit's title, its figures in the same two-pairs-to-a-row list as the
  // sector's, and its notes. Each group folds away under its title's
  // triangle. Which groups are folded is kept by title ("Fleet a" is the same
  // fleet in any sector) for as long as the page is open, so a re-render
  // after a command or a new selection leaves them as the player set them.
  renderUnits(units) {
    const area = this.card.querySelector("[data-inspector-field='units']")
    area.hidden = !units
    if (!units) {
      area.replaceChildren()
      return
    }

    this.foldedUnitGroups ||= new Set()
    area.replaceChildren(...units.groups.map(group => {
      const section = document.createElement("details")
      section.className = "pe-inspector__group"
      section.open = !this.foldedUnitGroups.has(group.title)
      section.addEventListener("toggle", () => {
        if (section.open) this.foldedUnitGroups.delete(group.title)
        else this.foldedUnitGroups.add(group.title)
      })
      const heading = document.createElement("summary")
      heading.className = "pe-inspector__group-title"
      heading.textContent = group.title
      section.append(heading)
      for (const unit of group.units) {
        const item = document.createElement("div")
        item.className = "pe-inspector__unit"
        const title = document.createElement("p")
        title.className = "pe-inspector__unit-title"
        title.textContent = unit.title
        const stats = document.createElement("dl")
        stats.className = "pe-inspector__stats"
        stats.append(...this.statPairs(unit.stats))
        item.append(title, stats)
        for (const text of unit.notes) {
          const note = document.createElement("p")
          note.className = "pe-inspector__unit-note"
          note.textContent = text
          item.append(note)
        }
        section.append(item)
      }
      return section
    }))
  }

  // While the server is asking, the command field is an answer field, so the
  // button that fills a command into it is unavailable.
  updateCardButtons() {
    if (!this.card) return
    for (const button of this.card.querySelectorAll("[data-inspector-text]")) button.disabled = this.asking
  }

  // ── Map layers ────────────────────────────────────────────────────────

  // Each layer reads one figure off an owned cell's data-sector and the figure
  // is shown as the strength of a fill. Efficiency and mobility have fixed
  // ceilings; civilians, military and food scale to the largest owned sector,
  // since a sector's stock has no ceiling worth shading against.
  static LAYERS = {
    efficiency: { read: sector => sector.effic, max: () => 100 },
    mobility: { read: sector => sector.mobil, max: () => 127 },
    civilians: { read: sector => sector.items?.c, max: null },
    military: { read: sector => sector.items?.m, max: null },
    food: { read: sector => sector.items?.f, max: null }
  }

  restoreLayer() {
    let stored = null
    try {
      stored = window.localStorage.getItem(this.constructor.LAYER_STORAGE_KEY)
    } catch {
      stored = null
    }
    // A stored layer this game doesn't offer (food, in a game without it)
    // falls back to none.
    const offered = this.layerButtonTargets.some(button => button.dataset.layer === stored)
    const known = stored in this.constructor.LAYERS || stored === this.constructor.DISTRIBUTION_LAYER
    this.layer = offered && known ? stored : "none"
    this.applyLayer()
    if (this.layer === this.constructor.DISTRIBUTION_LAYER) this.fetchDistribution()
  }

  chooseLayer(event) {
    this.layer = event.currentTarget.dataset.layer
    try {
      window.localStorage.setItem(this.constructor.LAYER_STORAGE_KEY, this.layer)
    } catch {
      // The choice just isn't kept for next time.
    }
    this.applyLayer()
    if (this.layer === this.constructor.DISTRIBUTION_LAYER) this.fetchDistribution()
  }

  applyLayer() {
    const spec = this.constructor.LAYERS[this.layer]
    const owned = this.mapCells().map(cell => ({ cell, sector: this.sectorAt(Number(cell.dataset.x), Number(cell.dataset.y))?.sector }))
    for (const { cell } of owned) {
      cell.removeAttribute("data-layer-fill")
      cell.style.removeProperty("--pe-layer-fill")
    }
    const distribution = this.layer === this.constructor.DISTRIBUTION_LAYER
    this.element.dataset.mapLayer = spec || distribution ? this.layer : "none"
    // Exactly one button is pressed.
    for (const button of this.layerButtonTargets) {
      button.setAttribute("aria-pressed", String(button.dataset.layer === this.element.dataset.mapLayer))
    }
    this.drawDistribution()
    if (!spec) return

    const readings = owned.filter(o => o.sector).map(o => ({ ...o, value: Number(spec.read(o.sector)) || 0 }))
    const ceiling = spec.max ? spec.max() : Math.max(1, ...readings.map(r => r.value))
    for (const { cell, value } of readings) {
      const fill = Math.round(Math.min(1, value / ceiling) * 100)
      cell.dataset.layerFill = String(fill)
      cell.style.setProperty("--pe-layer-fill", `${fill}%`)
    }
  }

  // ── Distribution routes ───────────────────────────────────────────────

  // The Distribution layer colors no sector. It draws each of the player's
  // sectors that distributes elsewhere as a line along Empire's own best path
  // to its center, with an arrowhead there, and a cross on a sector with no
  // path (R-129). The routes are asked for once each time the layer is
  // chosen (DistributionRoutesController, no BTU cost) and drawn again from
  // that answer when the map reloads.
  static DISTRIBUTION_LAYER = "distribution"

  async fetchDistribution() {
    if (!this.hasDistributionUrlValue) return
    const asked = this.distributionRequest = Symbol("distribution")
    let routes = null
    try {
      const response = await fetch(this.distributionUrlValue, { headers: { Accept: "application/json" } })
      if (response.ok) routes = (await response.json()).routes
    } catch {
      routes = null
    }
    // A later choice of the layer has asked again; its answer wins.
    if (asked !== this.distributionRequest) return
    this.distributionRoutes = routes
    this.drawDistribution()
  }

  drawDistribution() {
    this.distributionOverlay?.remove()
    this.distributionOverlay = null
    if (this.layer !== this.constructor.DISTRIBUTION_LAYER || !this.distributionRoutes) return

    const overlay = this.overlay("pe-map__distribution")
    if (!overlay) return
    const { svg, toLocal } = overlay
    for (const route of this.distributionRoutes) {
      if (!route.path) {
        const center = this.cellCenter(route.x, route.y)
        if (center) svg.appendChild(this.cross(toLocal(center)))
        continue
      }
      const pieces = this.routePieces(walkRoute(route.x, route.y, route.path.replace(/h$/, ""), this.world()), toLocal)
      if (pieces.length === 0) continue
      const { line, head } = this.arrow(pieces.pop(), 10)
      for (const piece of [ ...pieces, line ]) {
        svg.appendChild(this.routeLine(piece, "var(--pe-route-distribution)", "pe-map__distribution-route", { width: 2, dashes: "none" }))
      }
      head.setAttribute("fill", "var(--pe-route-distribution)")
      svg.appendChild(head)
    }
    this.distributionOverlay = svg
  }

  // ── Units on the map ──────────────────────────────────────────────────

  onNationLoad(event) {
    if (event.target.id !== "nation-pane") return
    this.drawUnits()
    this.applySelection()
  }

  // One marker per kind per sector, a rectangle in the cell's corner whose
  // label names the units there. It is red if any of them is military (the
  // row's data-unit-military, from NationsHelper#unit_military?), else blue,
  // and hollow if any is below 100% efficiency, else solid. Only what the
  // Nation pane lists is drawn, and that is the player's own units from the
  // player's own session. A unit in a sector the map has no cell for is not
  // drawn.
  //
  // A sector's units are also listed by fleet, wing or army in the sector's
  // own hover (data-unit-tooltip, which map_controller.js adds under the
  // sector's lines) and each kind's in its marker's label. A marker has no
  // hover of its own, so only one tooltip shows. A plane or land unit aboard
  // a ship or land unit is listed under its carrier, so a marker whose units
  // are all aboard says so.
  drawUnits() {
    for (const old of this.element.querySelectorAll(".pe-map__unit")) old.remove()
    for (const old of this.element.querySelectorAll("[data-unit-tooltip]")) delete old.dataset.unitTooltip

    const source = document.querySelector("#nation-pane [data-sector-units]")
    this.sectorUnits = source ? JSON.parse(source.dataset.sectorUnits) : {}
    for (const [coords, units] of Object.entries(this.sectorUnits)) {
      const [x, y] = coords.split(",")
      const cell = this.cellAt(x, y)
      if (cell) cell.dataset.unitTooltip = units.hover.join("\n")
    }

    const groups = new Map()
    for (const row of document.querySelectorAll("#nation-pane tr[data-unit-kind]")) {
      const kind = row.dataset.unitKind
      if (!(kind in this.constructor.UNIT_KINDS)) continue
      const key = `${kind}:${row.dataset.unitX},${row.dataset.unitY}`
      if (!groups.has(key)) {
        groups.set(key, { kind, x: row.dataset.unitX, y: row.dataset.unitY, labels: [], military: false, damaged: false })
      }
      const group = groups.get(key)
      group.labels.push(row.dataset.unitLabel)
      if (row.dataset.unitMilitary === "true") group.military = true
      if (Number(row.dataset.unitEffic) < 100) group.damaged = true
    }

    for (const { kind, x, y, labels, military, damaged } of groups.values()) {
      const cell = this.cellAt(x, y)
      if (!cell) continue
      const marker = document.createElement("span")
      marker.className = `pe-map__unit pe-map__unit--${kind}`
      marker.classList.add(military ? "pe-map__unit--military" : "pe-map__unit--economic")
      if (damaged) marker.classList.add("pe-map__unit--damaged")
      marker.dataset.unitKind = kind
      const traits = [military ? "military" : "economic"]
      if (damaged) traits.push("below 100% efficiency")
      const plural = labels.length > 1 ? "s" : ""
      const lines = this.sectorUnits[`${x},${y}`]?.labels?.[kind]
      const listed = lines ? lines.join("; ") : `${labels.join(", ")}, all aboard other units`
      const description = `${this.constructor.UNIT_KINDS[kind]}${plural}: ${listed} (${traits.join(", ")})`
      marker.setAttribute("role", "img")
      marker.setAttribute("aria-label", description)
      cell.appendChild(marker)
    }
    this.applyUnitSelection()
  }

  // A click on a unit's location in the Nation pane. The shared coordinate-link
  // handler has already scrolled to and selected the sector; this marks the
  // unit kind's marker there.
  onUnitLink(event) {
    const link = event.target.closest("[data-unit-link]")
    if (!link) return
    this.selectedUnit = {
      kind: link.dataset.unitLink, x: link.dataset.coordinateX, y: link.dataset.coordinateY
    }
    this.applyUnitSelection()
  }

  applyUnitSelection() {
    for (const old of this.element.querySelectorAll(".pe-map__unit--selected")) {
      old.classList.remove("pe-map__unit--selected")
    }
    if (!this.selectedUnit) return
    const { kind, x, y } = this.selectedUnit
    this.cellAt(x, y)?.querySelector(`.pe-map__unit[data-unit-kind="${kind}"]`)?.classList.add("pe-map__unit--selected")
  }

  // ── Map navigation ────────────────────────────────────────────────────

  zoomIn() { this.zoomTo(this.zoomIndex + 1) }
  zoomOut() { this.zoomTo(this.zoomIndex - 1) }

  // The scroll position is scaled with the zoom so the part of the map in the
  // middle of the view stays there.
  zoomTo(index) {
    const steps = this.constructor.ZOOM_STEPS
    const next = Math.max(0, Math.min(steps.length - 1, index))
    if (next === this.zoomIndex) return

    const ratio = steps[next] / steps[this.zoomIndex]
    const before = ["x", "y"].map(axis => this.scrollerFor(axis))
    const positions = before.map((scroller, i) => scroller && this.axisState(scroller, i === 0 ? "x" : "y"))
    this.zoomIndex = next
    this.applyView()
    positions.forEach((state, i) => {
      if (!state) return
      const center = state.position + state.size / 2
      this.setScroll(before[i], i === 0 ? "x" : "y", center * ratio - state.size / 2)
    })
    if (this.lastText) this.update(this.lastText)
    this.drawDistribution()
  }

  applyView() {
    this.element.style.setProperty("--pe-map-zoom", String(this.constructor.ZOOM_STEPS[this.zoomIndex]))
  }

  // The capital as the Nation pane's own xdump country record gives it, or
  // failing that the first sector the map shows as a capital.
  centerCapital() {
    const stats = document.querySelector("#nation-pane [data-capital-x]")
    let cell = stats && stats.dataset.capitalX !== "" ? this.cellAt(stats.dataset.capitalX, stats.dataset.capitalY) : null
    cell ||= this.mapCells().find(c => c.classList.contains("pe-map__cell--own") && c.textContent.trim() === "c")
    if (cell) this.centerOn(cell)
  }

  centerOn(cell) {
    const rect = cell.getBoundingClientRect()
    for (const axis of ["x", "y"]) {
      const scroller = this.scrollerFor(axis)
      if (!scroller) continue
      const box = scroller.getBoundingClientRect()
      const delta = axis === "x"
        ? (rect.left + rect.width / 2) - (box.left + box.width / 2)
        : (rect.top + rect.height / 2) - (box.top + box.height / 2)
      this.setScroll(scroller, axis, this.axisState(scroller, axis).position + delta)
    }
    if (this.lastText) this.update(this.lastText)
  }

  axisState(scroller, axis) {
    return axis === "x"
      ? { position: scroller.scrollLeft, size: scroller.clientWidth }
      : { position: scroller.scrollTop, size: scroller.clientHeight }
  }

  setScroll(scroller, axis, value) {
    if (axis === "x") scroller.scrollLeft = value
    else scroller.scrollTop = value
  }

  // The nearest ancestor of the map that can scroll along an axis: the map's
  // own box sideways, and the scroll area under the controls row up and down,
  // inline or full-size.
  scrollerFor(axis) {
    let node = this.element.querySelector("table.pe-map")
    while (node && node !== document.body) {
      const style = window.getComputedStyle(node)
      const overflow = axis === "x" ? style.overflowX : style.overflowY
      const room = axis === "x" ? node.scrollWidth > node.clientWidth : node.scrollHeight > node.clientHeight
      if (["auto", "scroll"].includes(overflow) && room) return node
      node = node.parentElement
    }
    return null
  }

  // Dragging the map with a mouse pans it. A drag that moved is not a click on
  // the cell it ended over. Touch already scrolls natively.
  onDragStart(event) {
    if (event.pointerType !== "mouse" || event.button !== 0 || !event.target.closest("table.pe-map")) return
    this.drag = { x: event.clientX, y: event.clientY, moved: false,
                  sx: this.scrollerFor("x"), sy: this.scrollerFor("y") }
    document.addEventListener("pointermove", this.onDragMove)
    document.addEventListener("pointerup", this.onDragEnd)
  }

  onDragMove(event) {
    const drag = this.drag
    if (!drag) return
    const dx = event.clientX - drag.x
    const dy = event.clientY - drag.y
    if (!drag.moved && Math.hypot(dx, dy) < 5) return
    drag.moved = true
    if (drag.sx) drag.sx.scrollLeft -= event.clientX - (drag.lastX ?? drag.x)
    if (drag.sy) drag.sy.scrollTop -= event.clientY - (drag.lastY ?? drag.y)
    drag.lastX = event.clientX
    drag.lastY = event.clientY
  }

  onDragEnd() {
    document.removeEventListener("pointermove", this.onDragMove)
    document.removeEventListener("pointerup", this.onDragEnd)
    if (this.drag?.moved) this.justDragged = true
    this.drag = null
    if (this.justDragged) setTimeout(() => { this.justDragged = false }, 0)
  }

  suppressDragClick(event) {
    if (!this.justDragged) return
    event.stopPropagation()
    event.preventDefault()
    this.justDragged = false
  }

  // ── Helpers ───────────────────────────────────────────────────────────

  mapCells() {
    return Array.from(this.element.querySelectorAll("td[data-x]"))
  }
}
