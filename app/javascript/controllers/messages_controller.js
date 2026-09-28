// The compose form on the messages page. A telegram names its recipients; an
// announce or allied broadcast does not, so the recipients field shows only
// while "a country" is selected.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["recipients"]

  connect() {
    this.toggle()
  }

  toggle(event) {
    const kind = event?.target?.value ?? this.element.querySelector("[name='message[kind]']")?.value
    this.recipientsTarget.hidden = kind !== "direct"
  }
}