import { Controller } from "@hotwired/stimulus"

// Sits on a search field and submits its form once typing pauses, so the
// search needs no button. The field is data-turbo-permanent, so when the
// results replace the frame (or the page) around it, this same element, with
// its focus and cursor, moves into the new form. That is also why the timer
// isn't cleared on disconnect: a pause that ends while results are loading
// still submits, to whichever form the field is in by then.
export default class extends Controller {
  static values = { delay: { type: Number, default: 300 } }

  typed() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => {
      if (this.element.isConnected) this.element.form?.requestSubmit()
    }, this.delayValue)
  }
}
