import { Controller } from "@hotwired/stimulus"

// Coordinates used to live in the grid's own axis row/column; those are gone
// now (traded for a denser grid), so a cell's coordinates, allegiance, and —
// for an owned sector — its census/resource figures show in a tooltip on
// hover instead. Positioned in the fixed viewport rather than anchored to
// the cell, so it's never clipped by the pane's own overflow:auto scrolling.
export default class extends Controller {
  // What has hover text, and what it says. world_map_controller.js has its own.
  cellSelector = "[data-tooltip]"

  // The player's ships there, by fleet, go under the sector's own lines
  // (map_interaction_controller.js sets data-unit-tooltip).
  textFor(cell) {
    const units = cell.dataset.unitTooltip
    return units ? `${cell.dataset.tooltip}\n${units}` : cell.dataset.tooltip
  }

  connect() {
    this.tooltip = document.createElement("div")
    this.tooltip.className = "pe-map__tooltip"
    this.tooltip.hidden = true
    document.body.appendChild(this.tooltip)

    this.onOver = this.onOver.bind(this)
    this.onOut = this.onOut.bind(this)
    this.onMove = this.onMove.bind(this)
    this.element.addEventListener("mouseover", this.onOver)
    this.element.addEventListener("mouseout", this.onOut)
    this.element.addEventListener("mousemove", this.onMove)
  }

  disconnect() {
    this.element.removeEventListener("mouseover", this.onOver)
    this.element.removeEventListener("mouseout", this.onOut)
    this.element.removeEventListener("mousemove", this.onMove)
    this.tooltip.remove()
  }

  onOver(event) {
    const cell = event.target.closest(this.cellSelector)
    if (!cell) return

    this.tooltip.textContent = this.textFor(cell)
    this.tooltip.hidden = false
    this.position(event)
  }

  onMove(event) {
    if (!this.tooltip.hidden) this.position(event)
  }

  onOut(event) {
    const cell = event.target.closest(this.cellSelector)
    if (!cell || (event.relatedTarget && cell.contains(event.relatedTarget))) return

    this.tooltip.hidden = true
  }

  position(event) {
    const offset = 12
    const rect = this.tooltip.getBoundingClientRect()
    let left = event.clientX + offset
    let top = event.clientY + offset
    if (left + rect.width > window.innerWidth) left = event.clientX - offset - rect.width
    if (top + rect.height > window.innerHeight) top = event.clientY - offset - rect.height
    // A tooltip too big to fit on either side of the pointer stays on screen.
    left = Math.max(0, Math.min(left, window.innerWidth - rect.width))
    top = Math.max(0, Math.min(top, window.innerHeight - rect.height))

    this.tooltip.style.left = `${left}px`
    this.tooltip.style.top = `${top}px`
  }
}
