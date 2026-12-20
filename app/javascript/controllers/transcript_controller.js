import { Controller } from "@hotwired/stimulus"

const OPEN_QUESTION = "empire-open-question"

// Keeps the transcript complete when the websocket drops.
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
export default class extends Controller {
  static values = { url: String, position: Number }

  connect() {
    // What the last fetch covered: a broadcast of any of it is a repeat.
    this.fetched = { from: 0, to: 0 }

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
    let missed
    try {
      const response = await fetch(`${this.urlValue}?after=${after}`, { headers: { Accept: "application/json" } })
      if (!response.ok || response.redirected) return
      missed = await response.json()
    } catch {
      return
    }
    if (!this.element.isConnected) return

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

  replace(id, html) {
    const element = document.getElementById(id)
    if (element) element.outerHTML = html
  }
}
