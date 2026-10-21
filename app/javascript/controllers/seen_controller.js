import { Controller } from "@hotwired/stimulus"

// Tells the server the play page is still open, so a player watching through
// an update is not told they missed it. Posts on an interval while the page
// exists, and once more as it is being left.
export default class extends Controller {
  static values = { url: String, interval: { type: Number, default: 60000 } }

  connect() {
    this.leaving = () => this.ping()
    window.addEventListener("pagehide", this.leaving)
  }

  disconnect() {
    clearInterval(this.timer)
    window.removeEventListener("pagehide", this.leaving)
  }

  // Runs at connect and whenever the interval value changes.
  intervalValueChanged() {
    clearInterval(this.timer)
    this.timer = setInterval(() => this.ping(), this.intervalValue)
  }

  ping() {
    const token = document.querySelector("meta[name='csrf-token']")?.content
    // keepalive lets the request finish after the page has gone.
    fetch(this.urlValue, {
      method: "POST",
      headers: { "X-CSRF-Token": token || "" },
      credentials: "same-origin",
      keepalive: true
    }).catch(() => {})
  }
}
