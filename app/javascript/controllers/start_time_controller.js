import { Controller } from "@hotwired/stimulus"
import { isOpen } from "play_hours"

const MINUTE_MS = 60 * 1000
// How long after each minute starts the text is rewritten. A chosen time is
// always on a whole minute, so exactly on the minute the time left is a whole
// number, and rounding it down then would give the figure for the minute
// just ending.
const REFRESH_LAG_MS = 100

// The new-game form's start time. When the page loads with the field empty, it
// fills it with a time defaultAheadMinutes from now, rounded up to the next
// roundMinutes, in the browser's zone. Under the field it says how far off
// the chosen time is ("95 minutes from now", "39 hours from now"), and says
// it again just after the start of each minute, since the clock moves and the
// field doesn't.
//
// With minAheadMinutes or maxAheadMinutes set (the player's form), a time
// outside them is marked invalid on the field, so the browser won't submit
// the form, and the text says why. The server checks the same limits
// (PlayerGameCreation::EARLIEST_START and LATEST_START). On either form, so is a
// time outside the hours of play chosen above it (D-91).
export default class extends Controller {
  static targets = ["input", "description"]
  static values = {
    defaultAheadMinutes: Number,
    roundMinutes: Number,
    minAheadMinutes: Number,
    maxAheadMinutes: Number
  }

  connect() {
    if (!this.inputTarget.value && this.hasDefaultAheadMinutesValue) {
      const roundMs = (this.roundMinutesValue || 1) * MINUTE_MS
      const target = Date.now() + this.defaultAheadMinutesValue * MINUTE_MS
      this.inputTarget.value = localValue(new Date(Math.ceil(target / roundMs) * roundMs))
    }
    this.refresh()
    this.scheduleRefresh()
  }

  disconnect() {
    clearTimeout(this.timeout)
  }

  scheduleRefresh() {
    this.timeout = setTimeout(() => {
      this.refresh()
      this.scheduleRefresh()
    }, MINUTE_MS - (Date.now() % MINUTE_MS) + REFRESH_LAG_MS)
  }

  refresh() {
    const value = this.inputTarget.value
    // A datetime-local value has no offset, so Date reads it as local time.
    const start = value ? new Date(value) : null
    if (!start || isNaN(start)) {
      this.inputTarget.setCustomValidity("")
      this.descriptionTarget.textContent = ""
      delete this.descriptionTarget.dataset.state
      return
    }

    const now = Date.now()
    const aheadMinutes = (start - now) / MINUTE_MS
    let problem = ""
    if (this.hasMinAheadMinutesValue && aheadMinutes < this.minAheadMinutesValue) {
      problem = `Choose a time at least ${durationText(this.minAheadMinutesValue)} from now.`
    } else if (this.hasMaxAheadMinutesValue && aheadMinutes > this.maxAheadMinutesValue) {
      problem = `Choose a time at most ${durationText(this.maxAheadMinutesValue)} from now.`
    } else if (!isOpen(start, this.hour("opens"), this.hour("closes"))) {
      problem = "Choose a time during the hours of play."
    }

    this.inputTarget.setCustomValidity(problem)
    const text = relativeText(start, now)
    this.descriptionTarget.textContent = problem ? `${text}. ${problem}` : text
    if (problem) {
      this.descriptionTarget.dataset.state = "bad"
    } else {
      delete this.descriptionTarget.dataset.state
    }
  }

  // One of the hours hours_slider_controller.js keeps in the form, in UTC.
  hour(name) {
    return Number(this.element.closest("form").querySelector(`[name$="[${name}_utc_hour]"]`).value)
  }
}

// "less than a minute from now", "95 minutes from now", "39 hours from now",
// "12 days from now"; "5 minutes ago" for a time already past. Each figure is
// rounded down, so a time 9 minutes 50 seconds off reads "9 minutes".
function relativeText(date, now) {
  const ms = date - now
  const minutes = Math.floor(Math.abs(ms) / MINUTE_MS)
  const suffix = ms >= 0 ? "from now" : "ago"
  if (minutes < 1) return `less than a minute ${suffix}`

  return `${durationText(minutes)} ${suffix}`
}

// Minutes up to two hours, hours under 72, days after that.
function durationText(minutes) {
  const plural = (n, unit) => `${n} ${unit}${n === 1 ? "" : "s"}`
  if (minutes <= 120) return plural(minutes, "minute")
  if (minutes < 72 * 60) return plural(Math.floor(minutes / 60), "hour")
  return plural(Math.floor(minutes / (24 * 60)), "day")
}

function localValue(date) {
  const pad = (n) => String(n).padStart(2, "0")
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}` +
    `T${pad(date.getHours())}:${pad(date.getMinutes())}`
}
