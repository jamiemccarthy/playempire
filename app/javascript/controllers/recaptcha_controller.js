import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { siteKey: { type: String, default: "" }, action: { type: String, default: "signup" } }

  connect() {
    if (this.siteKeyValue === "") return    // dev with no key — server passes through

    this.form = this.element.tagName === "FORM" ? this.element : this.element.closest("form")
    if (!this.form) return

    this.handleSubmit = this.handleSubmit.bind(this)
    this.form.addEventListener("submit", this.handleSubmit)
  }

  disconnect() {
    if (this.form) this.form.removeEventListener("submit", this.handleSubmit)
  }

  handleSubmit(event) {
    if (this.submitted) return
    if (typeof grecaptcha === "undefined") return

    event.preventDefault()
    grecaptcha.ready(() => {
      grecaptcha.execute(this.siteKeyValue, { action: this.actionValue }).then((token) => {
        let input = this.form.querySelector('input[name="recaptcha_token"]')
        if (!input) {
          input = document.createElement("input")
          input.type = "hidden"
          input.name = "recaptcha_token"
          this.form.appendChild(input)
        }
        input.value = token
        this.submitted = true
        this.form.submit()
      })
    })
  }
}
