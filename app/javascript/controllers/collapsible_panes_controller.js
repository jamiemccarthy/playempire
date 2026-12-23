import { Controller } from "@hotwired/stimulus"

const COOKIE = "collapsed_panes"
const YEAR = 365 * 24 * 60 * 60

// The [-] and [+] boxes that collapse the play page's sidebar, map and sector
// box to a bar and open them again (R-171). The collapsed ones are named in
// this element's data-collapsed, which the stylesheet reads, and in a cookie,
// from which the server draws the next page (CollapsiblePanesHelper).
//
// A collapsed pane is invisible but still in the page: it goes on refreshing,
// keeps its scroll position, and can still open its modal.
export default class extends Controller {
  static targets = ["toggle"]

  // A page the browser kept from earlier may not match the latest choice.
  connect() {
    const saved = document.cookie.split("; ").find((cookie) => cookie.startsWith(`${COOKIE}=`))
    this.show(new Set((saved?.split("=")[1] || "").split(".").filter(Boolean)))
  }

  toggle({ currentTarget }) {
    const { pane } = currentTarget.dataset
    const collapsed = new Set(this.element.dataset.collapsed.split(" ").filter(Boolean))
    if (!collapsed.delete(pane)) collapsed.add(pane)

    const secure = window.location.protocol === "https:" ? "; secure" : ""
    document.cookie = `${COOKIE}=${[...collapsed].join(".")}; path=/; max-age=${YEAR}; samesite=lax${secure}`
    this.keepingLatestOutput(() => this.show(collapsed))
  }

  show(collapsed) {
    this.element.dataset.collapsed = [...collapsed].join(" ")
    for (const toggle of this.toggleTargets) {
      const closed = collapsed.has(toggle.dataset.pane)
      const label = `${closed ? "Open" : "Collapse"} the ${toggle.dataset.name}`
      toggle.textContent = closed ? "[+]" : "[-]"
      toggle.title = label
      toggle.setAttribute("aria-label", label)
    }
  }

  // The transcript changes size with the panes. One scrolled to its end stays
  // there, so opening a pane doesn't push the newest lines out of sight.
  keepingLatestOutput(change) {
    const transcript = document.getElementById("empire-transcript")
    const atEnd = transcript.scrollHeight - transcript.scrollTop - transcript.clientHeight < 5
    change()
    if (atEnd) transcript.scrollTop = transcript.scrollHeight
  }
}
