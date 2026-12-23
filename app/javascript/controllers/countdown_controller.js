import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// Shows a live countdown to a future timestamp. The timestamp is ISO 8601 in
// UTC (from the server); the label is replaced every second with a
// human-readable remaining time.
//
// At zero the label changes to the done text, and any "lead" words before it
// ("Starts") are hidden. With refresh-key set (the game's name, on the games
// list), the page is then fetched again until the server no longer lists the
// game as pending: the job that starts it takes a moment. A page with
// something typed in a field waits, so the text isn't lost.
const REFRESH_EVERY = 10000
const MAX_REFRESHES = 3

// How many times the page was refreshed for each key. Kept outside the
// controller because each refresh replaces it with a new one.
const refreshes = new Map()

export default class extends Controller {
  static values = { startsAt: String, doneText: String, refreshKey: String }
  static targets = ["label", "lead"]

  connect() {
    this.target = new Date(this.startsAtValue).getTime()
    this.timer = setInterval(() => this.tick(), 1000)
    this.tick()
  }

  disconnect() {
    clearInterval(this.timer)
  }

  tick() {
    const remaining = this.target - Date.now()

    if (remaining <= 0) {
      this.labelTarget.textContent = this.doneTextValue
      this.leadTargets.forEach((lead) => { lead.hidden = true })
      clearInterval(this.timer)
      if (this.refreshKeyValue) this.timer = setInterval(() => this.refreshPage(), REFRESH_EVERY)
      return
    }

    this.labelTarget.textContent = this.format(remaining)
  }

  refreshPage() {
    const count = refreshes.get(this.refreshKeyValue) || 0
    if (count >= MAX_REFRESHES) return clearInterval(this.timer)
    if ([...document.querySelectorAll("input[type=text]")].some((field) => field.value)) return

    refreshes.set(this.refreshKeyValue, count + 1)
    Turbo.visit(window.location.href, { action: "replace" })
  }

  format(ms) {
    const totalSeconds = Math.floor(ms / 1000)
    const days = Math.floor(totalSeconds / 86400)
    const hours = Math.floor((totalSeconds % 86400) / 3600)
    const minutes = Math.floor((totalSeconds % 3600) / 60)
    const seconds = totalSeconds % 60

    if (days > 0) {
      return `${days}d ${hours}h ${minutes}m`
    } else if (hours > 0) {
      return `${hours}h ${minutes}m ${seconds}s`
    } else if (minutes > 0) {
      return `${minutes}m ${seconds}s`
    } else {
      return `${seconds}s`
    }
  }
}
