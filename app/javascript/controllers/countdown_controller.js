import { Controller } from "@hotwired/stimulus"

// Shows a live countdown to a future timestamp, then switches to "started"
// once it passes. The timestamp is ISO 8601 in UTC (from the server); the
// label is replaced every second with a human-readable remaining time.
//
// After the countdown reaches zero, the label changes to the done text
// ("Started" unless done-text is set; the play page's game clock uses
// "updating…") so the
// player is not left looking at a stale "0s" — the games list will refresh
// to show the game as running on the next navigation.
export default class extends Controller {
  static values = { startsAt: String, doneText: { type: String, default: "Started" } }
  static targets = ["label"]

  connect() {
    this.target = new Date(this.startsAtValue).getTime()
    this.tick()
    this.timer = setInterval(() => this.tick(), 1000)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  tick() {
    const remaining = this.target - Date.now()

    if (remaining <= 0) {
      this.labelTarget.textContent = this.doneTextValue
      clearInterval(this.timer)
      return
    }

    this.labelTarget.textContent = this.format(remaining)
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
