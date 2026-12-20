// Tells a player who is on another tab that something needs them: a count in
// the tab title, and, if they opted in, a browser notification. Only elements the
// server marked data-alert (a flash, an inform, or a new message) count; the text is never read.
import { Controller } from "@hotwired/stimulus"

const STORAGE_KEY = "pe-browser-notifications"
const BODIES = { flash: "Flash from another country", inform: "New message", message: "New message" }

export default class extends Controller {
  static targets = ["toggle", "status"]
  static values = { game: String }

  connect() {
    this.count = 0
    this.originalTitle = null
    this.notificationsOn = this.readChoice() && this.permission() === "granted"

    this.onVisibility = () => { if (!this.hidden()) this.clear() }
    document.addEventListener("visibilitychange", this.onVisibility)

    // Lines already in the transcript at connect are scrollback; only nodes
    // added afterwards are arrivals.
    // The alert feed carries new-message alerts, which are not transcript text.
    this.observer = new MutationObserver((mutations) => this.added(mutations))
    for (const id of ["empire-transcript", "tab-alert-feed"]) {
      const element = document.getElementById(id)
      if (element) this.observer.observe(element, { childList: true })
    }

    this.renderControl()
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.onVisibility)
    this.observer?.disconnect()
    this.clear()
  }

  async toggle() {
    if (!this.toggleTarget.checked) {
      this.notificationsOn = false
      this.writeChoice(false)
      return this.renderControl()
    }

    let permission = this.permission()
    if (permission === "default") {
      try { permission = await window.Notification.requestPermission() } catch { permission = "denied" }
    }
    this.notificationsOn = permission === "granted"
    this.writeChoice(this.notificationsOn)
    this.renderControl()
  }

  added(mutations) {
    if (!this.hidden()) return

    for (const mutation of mutations) {
      for (const node of mutation.addedNodes) {
        if (!(node instanceof Element)) continue
        // A transcript line arrives inside the element that says where it was
        // saved (empire/outputs/_output).
        const marked = node.matches("[data-alert]") ? node : node.querySelector("[data-alert]")
        if (marked) this.alert(marked.dataset.alert)
        if (node.parentElement?.id === "tab-alert-feed") node.remove()
      }
    }
  }

  alert(kind) {
    this.count += 1
    if (this.originalTitle === null) this.originalTitle = document.title
    document.title = `(${this.count}) ${this.originalTitle}`

    if (this.notificationsOn && this.permission() === "granted") {
      const notification = new window.Notification(this.gameValue, { body: BODIES[kind] || BODIES.inform })
      notification.onclick = () => { window.focus(); notification.close() }
    }
  }

  clear() {
    if (this.originalTitle !== null) document.title = this.originalTitle
    this.originalTitle = null
    this.count = 0
  }

  hidden() {
    return document.visibilityState === "hidden"
  }

  permission() {
    return "Notification" in window ? window.Notification.permission : "unsupported"
  }

  renderControl() {
    const permission = this.permission()
    this.toggleTarget.checked = this.notificationsOn
    this.toggleTarget.disabled = permission === "unsupported" || permission === "denied"
    this.statusTarget.textContent =
      permission === "unsupported" ? "This browser does not support notifications." :
      permission === "denied" ? "Notifications are blocked in this browser." :
      this.notificationsOn ? "On, while this tab is hidden." : ""
  }

  readChoice() {
    try { return window.localStorage.getItem(STORAGE_KEY) === "on" } catch { return false }
  }

  writeChoice(on) {
    try { window.localStorage.setItem(STORAGE_KEY, on ? "on" : "off") } catch { /* works without it */ }
  }
}
