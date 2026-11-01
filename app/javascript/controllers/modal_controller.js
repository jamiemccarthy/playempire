import { Controller } from "@hotwired/stimulus"

// A native <dialog> info pane dropped over the play page: Messages,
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
//
// The Command help dialog browses the manual: openAt loads a given page into
// its frame, and links inside the frame move between pages without leaving it.
// With a back target, the dialog keeps the pages read since it was opened,
// and Back returns through them to where each was scrolled.
export default class extends Controller {
  static targets = ["dialog", "frame", "back"]
  static values = { url: String, inline: Boolean }

  open() {
    if (this.hasFrameTarget && !this.frameTarget.src) {
      this.frameTarget.src = this.urlValue
    }
    // showModal() throws on a dialog that is already open, and an inline one
    // always is.
    this.showModal()
  }

  // Opens the dialog on a particular page: the url comes from an action param
  // (data-modal-url-param) or an event's detail.url. An event from a link
  // keeps the browser from following it.
  openAt(event) {
    const url = event.params?.url || event.detail?.url
    if (!url) return
    event.preventDefault()
    this.history = []
    this.goingBack = false
    // The frame still holds the last page read until the new one arrives, so
    // it shows a loading line instead. Setting src fetches even when it is
    // the url the frame already has.
    this.frameTarget.replaceChildren(this.loadingNotice())
    this.frameTarget.src = url
    this.updateBack()
    this.showModal()
  }

  loadingNotice() {
    const notice = document.createElement("p")
    notice.className = "pe-shell__pane-loading"
    notice.textContent = "Loading…"
    return notice
  }

  // turbo:before-fetch-request: the frame is about to load a page — a link or
  // the search form inside it, or openAt. Going forward, the current page
  // keeps how far down it was read and the new one joins the history, now
  // rather than when it arrives, so Back is right even straight after a
  // click. Hovering a link prefetches it with the same event, sent from the
  // link itself; that is not a visit, so only the frame's own fetches and its
  // forms' count.
  leavingPage(event) {
    const source = event.target
    const fromFrame = source === this.frameTarget || (source.tagName === "FORM" && this.frameTarget.contains(source))
    if (!fromFrame || this.goingBack) return

    this.history ||= []
    const current = this.history.at(-1)
    if (current) current.scroll = this.scroller()?.scrollTop || 0
    const url = event.detail.url.href
    if (this.sameUrl(current?.url, url)) {
      // Reloading the page already on top adds nothing.
    } else if (source.tagName === "FORM" && current && this.samePath(current.url, url)) {
      // The search runs as the reader types, so one search is many fetches
      // from the same page; Back should skip them all, not step through
      // each word typed.
      current.url = url
    } else {
      this.history.push({ url, scroll: 0 })
    }
    this.updateBack()
  }

  // turbo:before-frame-render: set the scroll as the new page goes in, so it
  // is never seen at the old page's position. A page reached forward starts
  // at its top; the page Back returned to goes back to where it was left.
  // A field the page marks data-modal-focus (the manual's search) then takes
  // the keyboard, without scrolling to it.
  pageRendering(event) {
    const render = event.detail.render
    const scroll = this.goingBack ? this.history.at(-1)?.scroll || 0 : 0
    this.goingBack = false
    event.detail.render = async (current, next) => {
      await render(current, next)
      const scroller = this.scroller()
      if (scroller) scroller.scrollTop = scroll
      this.frameTarget.querySelector("[data-modal-focus]")?.focus({ preventScroll: true })
    }
  }

  back() {
    if (!this.history || this.history.length < 2) return
    this.history.pop()
    this.goingBack = true
    this.frameTarget.src = this.history.at(-1).url
    this.updateBack()
  }

  updateBack() {
    if (this.hasBackTarget) this.backTarget.hidden = !this.history || this.history.length < 2
  }

  scroller() {
    return this.dialogTarget.querySelector(".pe-modal__scroll")
  }

  absolute(url) {
    return new URL(url, window.location.href).href
  }

  sameUrl(a, b) {
    return Boolean(a && b) && this.absolute(a) === this.absolute(b)
  }

  samePath(a, b) {
    return new URL(this.absolute(a)).pathname === new URL(this.absolute(b)).pathname
  }

  showModal() {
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
