import { Controller } from "@hotwired/stimulus"
import { clockText, openHours } from "play_hours"

// The new-game form's hours of play (D-91): one bar with two handles, over
// the 48 hours from noon to noon to noon, so that hours crossing midnight are
// one unbroken stretch. A position on the bar is a number of hours after its
// left end, 0 to 48.
//
// The handles stay at least an hour apart. Pulling one more than 24 hours from
// the other brings the other along, 24 hours behind it.
//
// Every position is the top of an hour UTC, which is what the form submits,
// in two hidden fields. In a zone a half or quarter hour off UTC the whole
// bar shifts by that much, so it runs from 12:30 PM, say. A stretch of 24
// hours submits 0 and 0: around the clock, wherever it was drawn.
const NOON = 12
const DAY = 24
const BAR = 2 * DAY
const MIDNIGHT = 12

export default class extends Controller {
  static targets = ["opens", "closes", "opensField", "closesField", "bar", "tick", "summary", "minutes"]

  connect() {
    const minutesAhead = -new Date().getTimezoneOffset()
    this.wholeHoursAhead = Math.floor(minutesAhead / 60)
    this.extraMinutes = minutesAhead - this.wholeHoursAhead * 60

    this.tickTargets.forEach((tick, i) => { tick.textContent = this.tickText(i * NOON) })
    this.placeHandles()
    this.refresh()
  }

  // From the hidden fields: 0 and 0 on a new form, the submitted hours when the
  // form comes back with an error.
  placeHandles() {
    const opens = Number(this.opensFieldTarget.value)
    const closes = Number(this.closesFieldTarget.value)
    if (opens === closes) return this.move(MIDNIGHT, MIDNIGHT + DAY)

    const length = openHours(opens, closes)
    // How far past noon it opens, 0 to 23, or up to a day earlier if it would
    // run off the end of the bar.
    let from = (((opens + this.wholeHoursAhead - NOON) % DAY) + DAY) % DAY + DAY
    while (from + length > BAR) from -= DAY
    this.move(from, from + length)
  }

  slideOpens() {
    const closes = Number(this.closesTarget.value)
    const opens = Math.min(Number(this.opensTarget.value), closes - 1)
    this.move(opens, Math.min(closes, opens + DAY))
    this.refresh()
  }

  slideCloses() {
    const opens = Number(this.opensTarget.value)
    const closes = Math.max(Number(this.closesTarget.value), opens + 1)
    this.move(Math.max(opens, closes - DAY), closes)
    this.refresh()
  }

  move(opens, closes) {
    this.opensTarget.value = opens
    this.closesTarget.value = closes
  }

  refresh() {
    const from = Number(this.opensTarget.value)
    const to = Number(this.closesTarget.value)
    const length = to - from
    const allDay = length === DAY

    this.opensFieldTarget.value = allDay ? 0 : this.utcHour(from)
    this.closesFieldTarget.value = allDay ? 0 : this.utcHour(to)
    this.opensTarget.setAttribute("aria-valuetext", this.timeText(from))
    this.closesTarget.setAttribute("aria-valuetext", this.timeText(to))
    this.barTarget.style.setProperty("--from", from / BAR)
    this.barTarget.style.setProperty("--to", to / BAR)

    // The server refuses the same thing (GameOptions#play_hours_errors).
    const most = length * 60
    const problem = !allDay && Number(this.minutesTarget.value) > most
      ? `Minutes per update can be at most ${most}, the minutes the game is open each day.`
      : ""
    this.minutesTarget.setCustomValidity(problem)

    const summary = allDay
      ? "Open around the clock."
      : `${this.timeText(from)} to ${this.timeText(to)}, ${length} ${length === 1 ? "hour" : "hours"} a day.`
    this.summaryTarget.textContent = problem ? `${summary} ${problem}` : summary
    if (problem) {
      this.summaryTarget.dataset.state = "bad"
    } else {
      delete this.summaryTarget.dataset.state
    }

    // The start time has to be during these hours (start_time_controller.js).
    this.dispatch("changed")
  }

  utcHour(position) {
    return (((NOON + position - this.wholeHoursAhead) % DAY) + DAY) % DAY
  }

  timeText(position) {
    return clockText(new Date(2000, 0, 1, (NOON + position) % DAY, this.extraMinutes))
  }

  tickText(position) {
    if (this.extraMinutes) return this.timeText(position)
    return position % DAY === 0 ? "Noon" : "Midnight"
  }
}
