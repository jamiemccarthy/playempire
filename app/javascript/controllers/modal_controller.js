import { Controller } from "@hotwired/stimulus"

// A native <dialog> info pane dropped over the play page (AJ5): Messages,
// Nation, and Map each get one. Open shows the pane, lazy-loading its frame
// the first time from the url value; Close dismisses it (button, Escape via
// the browser, or a click on the backdrop).
//
// The Nation and Map dialogs hold the page's own pane frames, which the
// command controller keeps loaded and refreshing as the world changes — so
// those panes stay current even while closed. The Messages dialog holds a
// plain lazy frame the modal fills on first open.
export default class extends Controller {
  static targets = ["dialog", "frame"]
  static values = { url: String }

  open() {
    if (this.hasFrameTarget && !this.frameTarget.src) {
      this.frameTarget.src = this.urlValue
    }
    this.dialogTarget.showModal()
  }

  // A click that lands on the <dialog> element itself is a click on the
  // backdrop (content clicks hit the children), and that click closes the pane.
  clickout(event) {
    if (event.target === this.dialogTarget) this.dialogTarget.close()
  }
}