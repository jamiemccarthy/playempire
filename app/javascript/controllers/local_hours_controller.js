import { Controller } from "@hotwired/stimulus"
import { clockText, nextHour } from "play_hours"

// Rewrites a game's hours of play, which the server gives in UTC, in the
// viewer's own time zone: "8:00 AM to 10:00 PM EST".
export default class extends Controller {
  static values = { opens: Number, closes: Number }

  connect() {
    const now = new Date()
    this.element.textContent =
      `${clockText(nextHour(now, this.opensValue))} to ${clockText(nextHour(now, this.closesValue), { zone: true })}`
  }
}
