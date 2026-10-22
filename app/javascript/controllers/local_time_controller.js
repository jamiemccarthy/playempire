import { Controller } from "@hotwired/stimulus"

// AP-style month abbreviations; NationsHelper::AP_MONTHS carries the same list.
const AP_MONTHS = ["Jan.", "Feb.", "March", "April", "May", "June", "July", "Aug.", "Sept.", "Oct.", "Nov.", "Dec."]
const REFRESH_MS = 30 * 1000

// Replaces a <time datetime="..."> element's UTC text with the same instant
// in the viewer's own time zone.
//
// Default format: medium date and short time, naming the zone.
// format="time": the time of day to the second, naming the zone.
// format="friendly": "just now", "N minutes ago", "N hours ago" (through 36
// hours), then "Oct. 21 14:51" in the viewer's zone. The friendly text is
// refreshed every 30 seconds while the element is on the page, and the exact
// time (with zone) goes in the title.
export default class extends Controller {
  static values = { format: String }

  connect() {
    this.date = new Date(this.element.getAttribute("datetime"))
    if (isNaN(this.date)) return

    if (this.formatValue === "friendly") {
      this.element.title = this.date.toLocaleString(undefined, { dateStyle: "medium", timeStyle: "long" })
      this.renderFriendly()
      this.timer = setInterval(() => this.renderFriendly(), REFRESH_MS)
    } else if (this.formatValue === "time") {
      this.element.textContent = this.date.toLocaleTimeString(undefined, {
        timeStyle: "long"
      })
    } else {
      this.element.textContent = this.date.toLocaleString(undefined, {
        dateStyle: "medium", timeStyle: "short", timeZoneName: "short"
      })
    }
  }

  disconnect() {
    clearInterval(this.timer)
  }

  renderFriendly() {
    this.element.textContent = friendlyTime(this.date, new Date())
  }
}

export function friendlyTime(date, now) {
  const seconds = Math.floor((now - date) / 1000)
  const minutes = Math.floor(seconds / 60)
  const hours = Math.floor(minutes / 60)
  const plural = (n, unit) => `${n} ${unit}${n === 1 ? "" : "s"} ago`

  if (seconds < 60) return "just now"
  if (minutes < 60) return plural(minutes, "minute")
  if (seconds <= 36 * 3600) return plural(hours, "hour")

  const pad = (n) => String(n).padStart(2, "0")
  return `${AP_MONTHS[date.getMonth()]} ${date.getDate()} ${pad(date.getHours())}:${pad(date.getMinutes())}`
}
