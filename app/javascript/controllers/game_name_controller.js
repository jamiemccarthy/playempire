import { Controller } from "@hotwired/stimulus"

// The new-game form's name. Once typing pauses it asks the server whether a
// new game could take the name, and says so under the field: what is wrong
// with it, or that it's available. A name with a problem is marked invalid,
// so the browser won't submit the form until it changes.
//
// A name still shorter than the minimum is left alone until the player leaves
// the field, since it is probably not finished. When the server can't be
// asked, nothing is shown, and submitting the form checks the name anyway.
export default class extends Controller {
  static targets = ["input", "message"]
  static values = { url: String, delay: { type: Number, default: 300 } }

  connect() {
    if (this.inputTarget.value) this.check()
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  typed() {
    clearTimeout(this.timer)
    this.show("")
    const { value, minLength, validity } = this.inputTarget
    if (!value || (value.length < minLength && !validity.patternMismatch)) return

    this.timer = setTimeout(() => this.check(), this.delayValue)
  }

  left() {
    clearTimeout(this.timer)
    if (this.inputTarget.value) this.check()
  }

  async check() {
    const name = this.inputTarget.value
    let answer
    try {
      const response = await fetch(`${this.urlValue}?${new URLSearchParams({ name })}`, {
        headers: { Accept: "application/json" }
      })
      if (!response.ok) return
      answer = await response.json()
    } catch {
      return
    }
    // The answer is for a name that has since been changed.
    if (this.inputTarget.value !== name) return

    if (answer.problem) {
      this.show(answer.problem, "bad")
    } else {
      this.show("This name is available.", "ok")
    }
  }

  show(text, state) {
    this.inputTarget.setCustomValidity(state === "bad" ? text : "")
    this.messageTarget.textContent = text
    if (state) {
      this.messageTarget.dataset.state = state
    } else {
      delete this.messageTarget.dataset.state
    }
  }
}
