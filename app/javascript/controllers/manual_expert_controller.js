import { Controller } from "@hotwired/stimulus"

// The manual's Expert checkbox. Unticked, the page lists leave out the pages
// Empire marks Expert and the whole Server chapter (CSS, keyed on the
// pe-manual--expert class this sets). The choice is kept in the browser, so
// every page of the manual, standalone or in the play page's modal, opens the
// way the reader left it.
export default class extends Controller {
  static targets = ["box"]
  static STORAGE_KEY = "pe-manual-expert"

  connect() {
    let stored = null
    try {
      stored = window.localStorage.getItem(this.constructor.STORAGE_KEY)
    } catch {
      stored = null
    }
    this.apply(stored === "true")
  }

  toggle() {
    try {
      window.localStorage.setItem(this.constructor.STORAGE_KEY, String(this.boxTarget.checked))
    } catch {
      // The choice just isn't kept for next time.
    }
    this.apply(this.boxTarget.checked)
  }

  // "Show Expert pages" beside a search whose matches Expert is hiding.
  show() {
    this.boxTarget.checked = true
    this.toggle()
  }

  apply(expert) {
    this.boxTarget.checked = expert
    this.element.classList.toggle("pe-manual--expert", expert)
  }
}
