import { Controller } from "@hotwired/stimulus"

// Keeps a destructive button disabled until the text typed into the input
// matches an expected name exactly. The server checks the same name, so this
// only spares the admin a round trip.
export default class extends Controller {
  static values = { name: String }
  static targets = ["input", "button"]

  connect() {
    this.check()
  }

  check() {
    this.buttonTarget.disabled = this.inputTarget.value !== this.nameValue
  }
}
