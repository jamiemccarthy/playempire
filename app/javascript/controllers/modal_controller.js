import { Controller } from "@hotwired/stimulus"

// A native <dialog> info pane dropped over the play page (AJ5): Messages,
// Nation, and Map each get one. Open shows the pane as a modal, lazy-loading
// its frame the first time from the url value; Close dismisses it (button,
// Escape via the browser, or a click on the backdrop).
//
// An inline dialog (Nation, Map) is also the page's own pane: it sits open
// but non-modal in the page flow, holding the frame the command controller
// keeps loaded and refreshing. Open promotes that same element to a modal and
// closing drops it back inline, so the frame never moves in the DOM and is
// never reloaded just to be shown. The Messages dialog is not inline: it
// stays hidden until opened and holds a plain lazy frame.
export default class extends Controller {
  static targets = ["dialog", "frame"]
  static values = { url: String, inline: Boolean }

  open() {
    if (this.hasFrameTarget && !this.frameTarget.src) {
      this.frameTarget.src = this.urlValue
    }
    // showModal() throws on a dialog that is already open, and an inline one
    // always is.
    if (this.dialogTarget.open) this.dialogTarget.close()
    this.dialogTarget.showModal()
  }

  // The dialog's close event. The event is queued, so by the time it fires
  // open() may already have reopened the dialog as a modal — hence the check.
  closed() {
    if (this.inlineValue && !this.dialogTarget.open) this.dialogTarget.show()
  }

  // A click that lands on the <dialog> element itself is a click on the
  // backdrop (content clicks hit the children), and that click closes the
  // pane. Inline, there is no backdrop and the click means nothing.
  clickout(event) {
    if (event.target === this.dialogTarget && this.dialogTarget.matches(":modal")) {
      this.dialogTarget.close()
    }
  }
}
