// A game's hours of play in the browser (D-91). The server's half is
// app/models/play_hours.rb. `opens` and `closes` are whole hours UTC; the
// same hour for both means around the clock.

const HOUR_MS = 60 * 60 * 1000
const DAY_MS = 24 * HOUR_MS

export function openHours(opens, closes) {
  return ((closes - opens + 24) % 24) || 24
}

export function isOpen(date, opens, closes) {
  const intoDay = date.getTime() % DAY_MS
  return (intoDay - opens * HOUR_MS + DAY_MS) % DAY_MS < openHours(opens, closes) * HOUR_MS
}

// The next time after `date` that it is `hour` o'clock UTC.
export function nextHour(date, hour) {
  const startOfDay = Math.floor(date.getTime() / DAY_MS) * DAY_MS
  const at = startOfDay + hour * HOUR_MS
  return new Date(at > date.getTime() ? at : at + DAY_MS)
}

// "8:00 AM" in the browser's own zone and wording, optionally naming the zone.
export function clockText(date, { zone = false } = {}) {
  return date.toLocaleTimeString(undefined, {
    hour: "numeric", minute: "2-digit", ...(zone ? { timeZoneName: "short" } : {})
  })
}
