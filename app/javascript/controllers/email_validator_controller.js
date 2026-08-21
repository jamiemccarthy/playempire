import { Controller } from "@hotwired/stimulus"

const ISEMAIL_OPTIONS = {
  allow_utf8_local_part: false,         // reject non-ASCII local parts; flip to true for international users
  domain_specific_validation: true,     // applies provider-specific rules (e.g. Gmail's stricter rules)
  host_blacklist: []                    // project-specific: e.g. ["mailinator.com"] to block disposable domains
}

export default class extends Controller {
  static targets = ["input", "indicator", "submit"]

  connect() {
    this.update = this.update.bind(this)
    this.inputTarget.addEventListener("input", this.update)
    this.inputTarget.addEventListener("blur", this.update)
    this.update()
  }

  disconnect() {
    this.inputTarget.removeEventListener("input", this.update)
    this.inputTarget.removeEventListener("blur", this.update)
  }

  update() {
    const value = this.inputTarget.value.trim()
    const empty = value.length === 0
    const valid = !empty && this.isEmail(value)

    if (this.hasIndicatorTarget) {
      if (empty) {
        this.indicatorTarget.textContent = ""
        this.indicatorTarget.dataset.state = "empty"
      } else if (valid) {
        this.indicatorTarget.textContent = "Looks like a valid email"
        this.indicatorTarget.dataset.state = "ok"
      } else {
        this.indicatorTarget.textContent = "Doesn't look like a valid email"
        this.indicatorTarget.dataset.state = "bad"
      }
    }

    if (this.hasSubmitTarget) this.submitTarget.disabled = !valid
  }

  isEmail(value) {
    if (typeof window.validator !== "undefined" && typeof window.validator.isEmail === "function") {
      return window.validator.isEmail(value, ISEMAIL_OPTIONS)
    }
    // Fallback if validator.js hasn't loaded yet — server still gates via the
    // email regex + the mailer rescue; this just keeps the form usable.
    return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value)
  }
}
