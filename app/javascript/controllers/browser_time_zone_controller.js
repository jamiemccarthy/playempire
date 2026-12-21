import { Controller } from "@hotwired/stimulus"

// The same step as the start field's (GameOptions::DEFAULT_START_ROUNDING).
const PICKER_STEP_MS = 10 * 60 * 1000

// Records the browser's IANA time zone name (e.g. "America/New_York") in a
// hidden field and names it in each time field's label, so the server can
// read the datetime-local values the admin types as local time on the chosen
// date.
//
// An empty end-time field is filled with the current local time, rounded up
// to the next 10 minutes, when it gains focus, so the native picker opens
// there. It is filled on focus rather than at page load so that a field never
// touched stays blank (blank means "no end") and the value is never older
// than the moment they reached for it. A fill left unchanged is cleared again
// when focus leaves. The start field fills itself at page load instead
// (start_time_controller.js).
export default class extends Controller {
  static targets = ["field", "zone"]

  connect() {
    this.filled = new WeakSet()
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    if (!zone) return

    this.fieldTarget.value = zone
    this.zoneTargets.forEach((el) => { el.textContent = zone })
  }

  fill(event) {
    const input = event.target
    if (input.value) return

    input.value = this.localValue(new Date(Math.ceil(Date.now() / PICKER_STEP_MS) * PICKER_STEP_MS))
    this.filled.add(input)
  }

  edited(event) {
    this.filled.delete(event.target)
  }

  release(event) {
    const input = event.target
    if (!this.filled.has(input)) return

    input.value = ""
    this.filled.delete(input)
  }

  localValue(date) {
    const pad = (n) => String(n).padStart(2, "0")
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}` +
      `T${pad(date.getHours())}:${pad(date.getMinutes())}`
  }
}
