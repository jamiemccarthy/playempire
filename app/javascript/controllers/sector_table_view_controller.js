import { Controller } from "@hotwired/stimulus"

// Ticks the first-session checklist's sector table step (R-104) once the
// player scrolls the map pane far enough to see the end of the sector table.
// Only a scroll counts: a table that is already in view when the page loads
// doesn't tick the step, because the point is that the player finds it by
// scrolling. The page also scrolls as a whole at narrow widths, so both
// scrolls are watched. The map pane is replaced on every refresh, so the table
// is looked up afresh on each check rather than kept.
export default class extends Controller {
  static values = { url: String }

  connect() {
    this.sent = false
    this.check = () => this.checkTable()
    this.element.addEventListener("scroll", this.check, { passive: true })
    window.addEventListener("scroll", this.check, { passive: true })
  }

  disconnect() {
    this.stopWatching()
  }

  stopWatching() {
    this.element.removeEventListener("scroll", this.check)
    window.removeEventListener("scroll", this.check)
  }

  checkTable() {
    if (this.sent) return

    // A collapsed table isn't seen, however far the pane scrolls.
    const table = this.element.querySelector("details.pe-sectors[open]")
    if (!table) return

    const end = table.getBoundingClientRect().bottom
    const pane = this.element.getBoundingClientRect()
    // Scrolled to the end or past it.
    if (end > Math.min(pane.bottom, window.innerHeight) + 1) return

    this.sent = true
    this.stopWatching()
    const token = document.querySelector("meta[name='csrf-token']")?.content
    // The server replaces the checklist over the country's stream.
    fetch(this.urlValue, {
      method: "POST",
      headers: { "X-CSRF-Token": token || "" },
      credentials: "same-origin"
    }).catch(() => {})
  }
}
