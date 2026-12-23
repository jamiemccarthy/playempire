import { Controller } from "@hotwired/stimulus"
import { clockText, isOpen, nextHour } from "play_hours"

// The play page's Send area in a game with hours of play (D-91). While the
// game is closed it says when it opens and holds the Send button disabled,
// which also stops Enter from submitting. The field stays usable, so a line
// can be written and its help read. An open page changes over by itself at
// closing and opening time; the server refuses a line sent outside the hours
// either way (PlaysController#refuse_while_closed).
export default class extends Controller {
  static targets = ["notice", "opening", "send"]
  static values = { opens: Number, closes: Number }

  connect() {
    this.refresh()
    this.timer = setInterval(() => this.refresh(), 1000)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  refresh() {
    const now = new Date()
    const open = isOpen(now, this.opensValue, this.closesValue)
    if (open === this.open) return

    this.open = open
    this.noticeTarget.hidden = open
    this.sendTarget.disabled = !open
    if (open) return

    const opening = nextHour(now, this.opensValue)
    this.openingTarget.dateTime = opening.toISOString()
    this.openingTarget.textContent = clockText(opening, { zone: true })
  }

  // Turbo enables the button again once a submission ends, which can be just
  // after closing time.
  sent() {
    if (this.open === false) this.sendTarget.disabled = true
  }
}
