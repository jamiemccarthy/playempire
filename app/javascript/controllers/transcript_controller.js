import { Controller } from "@hotwired/stimulus"

const OPEN_QUESTION = "empire-open-question"

// Keeps the transcript complete, and the panes current, when the websocket drops.
//
// Action Cable doesn't resend messages, so whatever is broadcast while the
// connection is dead never arrives. Everything that is broadcast to the
// transcript is also saved, and each output carries where it was saved
// (data-scrollback-from and -to, positions in the saved text). The page keeps
// the position it has reached, and fetches what was saved after it:
//  - each time the stream connects, including the first time, which covers
//    output sent between the page being rendered and the stream connecting;
//  - when an output arrives that doesn't start at that position, because
//    something before it was lost.
// The answer also holds the panes that only a broadcast updates, and the page
// replaces those that differ from what it shows. A lost pane update leaves no
// gap to notice, so with no reconnect it waits for one of the fetches above.
export default class extends Controller {
  static values = { url: String, position: Number }

  connect() {
    // What the last fetch covered: a broadcast of any of it is a repeat.
    this.fetched = { from: 0, to: 0 }

    // The ids of elements a broadcast replaced during the current fetch.
    this.replaced = new Set()
    this.streamAction = ({ target }) => this.replaced.add(target.getAttribute("target"))
    document.addEventListener("turbo:before-stream-render", this.streamAction)

    this.arrivals = new MutationObserver(() => { if (!this.accept()) this.catchUp() })
    this.arrivals.observe(this.element, { childList: true })

    // Turbo sets `connected` each time the subscription is confirmed. After a
    // connection that died without closing, the attribute was never removed,
    // so it is the setting of it that counts, not a change of value.
    this.stream = document.getElementById("empire-stream")
    this.connections = new MutationObserver(() => this.streamChanged())
    if (this.stream) this.connections.observe(this.stream, { attributes: true, attributeFilter: ["connected"] })
    this.streamChanged()
  }

  disconnect() {
    this.arrivals.disconnect()
    this.connections.disconnect()
    document.removeEventListener("turbo:before-stream-render", this.streamAction)
  }

  streamChanged() {
    if (this.stream?.hasAttribute("connected")) this.catchUp()
  }

  // Goes through the outputs not yet accounted for, in order. One that is next
  // moves the position on and loses its marks; one that a fetch already
  // brought is removed. Returns false when something before one is missing: it
  // stays marked until the fetch that fills the gap.
  accept() {
    let complete = true
    for (const output of this.element.querySelectorAll(":scope > [data-scrollback-to]")) {
      const from = Number(output.dataset.scrollbackFrom)
      const to = Number(output.dataset.scrollbackTo)
      if (from >= this.fetched.from && to <= this.fetched.to) {
        output.remove()
      } else if (from > this.positionValue) {
        complete = false
      } else {
        // Saved positions only start again when the game was replaced by a new
        // one of the same name; the last fetch says nothing about its output.
        if (from < this.positionValue) this.fetched = { from: 0, to: 0 }
        this.positionValue = to
        delete output.dataset.scrollbackFrom
        delete output.dataset.scrollbackTo
      }
    }
    return complete
  }

  // One fetch at a time; a reason to fetch that comes up during one is
  // answered by another after it.
  async catchUp() {
    this.wanted = true
    if (this.fetching) return

    this.fetching = true
    try {
      while (this.wanted) {
        this.wanted = false
        await this.fetchMissed()
      }
    } finally {
      this.fetching = false
    }
  }

  // A failed fetch changes nothing: the next reconnect, or the next output,
  // which will not start where the page left off, asks again.
  async fetchMissed() {
    const after = this.positionValue
    this.replaced.clear()
    let missed
    try {
      const response = await fetch(`${this.urlValue}?after=${after}`, { headers: { Accept: "application/json" } })
      if (!response.ok || response.redirected) return
      missed = await response.json()
    } catch {
      return
    }
    if (!this.element.isConnected) return

    this.showPanes(missed.panes)
    this.accept()
    // Output arrived meanwhile and is already shown, so this answer overlaps it.
    if (this.positionValue !== after) {
      this.wanted = true
      return
    }

    if (missed.lines) this.insert(missed)
    // Output newer than the answer brought its own prompt.
    if (missed.prompt && this.positionValue === missed.to) this.showPrompt(missed.prompt)
  }

  // The missed lines go before whatever arrived after them.
  insert({ from, to, lines }) {
    const block = document.createElement("div")
    block.innerHTML = lines
    this.element.insertBefore(block, this.element.querySelector(`:scope > [data-scrollback-to], :scope > #${OPEN_QUESTION}`))
    this.fetched = { from, to }
    this.positionValue = to
    this.accept()
  }

  // The prompt is replaced only if it changed, so that an ordinary reconnect
  // doesn't disturb what the player is typing.
  showPrompt({ type, text, html, btus, open_question: openQuestion }) {
    if (btus) this.replace("command-btus", btus)

    const shown = document.getElementById("empire-prompt")
    const same = shown?.dataset.promptType === type &&
      (type !== "argument" || shown.dataset.promptText.trim() === text.trim())
    if (same) return

    this.replace("empire-prompt", html)
    document.getElementById(OPEN_QUESTION)?.remove()
    if (openQuestion) this.element.insertAdjacentHTML("beforeend", openQuestion)
  }

  // A pane that a broadcast replaced while the answer was on its way is left
  // alone, since the answer may be older.
  showPanes(panes) {
    for (const [id, html] of Object.entries(panes)) {
      const shown = document.getElementById(id)
      if (!shown || this.replaced.has(id)) continue

      const template = document.createElement("template")
      template.innerHTML = html
      const current = template.content.firstElementChild
      if (!comparable(shown).isEqualNode(comparable(current))) shown.replaceWith(current)
    }
  }

  replace(id, html) {
    const element = document.getElementById(id)
    if (element) element.outerHTML = html
  }
}

// A copy of a pane without what can differ when nothing has changed: the form
// token, which is new in every response, and what other controllers set (the
// countdown's text, and whether a button is usable just now).
function comparable(pane) {
  const copy = pane.cloneNode(true)
  for (const token of copy.querySelectorAll("input[name='authenticity_token']")) token.remove()
  for (const label of copy.querySelectorAll("[data-countdown-target='label']")) label.textContent = ""
  for (const button of copy.querySelectorAll("button")) button.disabled = false
  return copy
}
