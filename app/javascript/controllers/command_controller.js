import { Controller } from "@hotwired/stimulus"

// The command input, and the transcript it feeds.
//
// Output never comes back in the response to a submission — it arrives over
// Action Cable, because a command can produce output for a while, and messages
// arrive that nobody asked for. So this clears the field on submit and lets the
// broadcast fill the transcript whenever it gets there.
export default class extends Controller {
  static targets = ["input", "transcript", "prompt", "pane"]
  static values = { paneReloadInterval: { type: Number, default: 6000 } }

  connect() {
    this.lastPaneReload = 0
    this.pendingPaneReload = null
    this.observer = new MutationObserver(() => {
      this.scrollToLatest()
      this.refreshPanes()
    })
    this.observer.observe(this.transcriptTarget, { childList: true })
    this.scrollToLatest()
  }

  disconnect() {
    this.observer?.disconnect()
    if (this.pendingPaneReload) clearTimeout(this.pendingPaneReload)
  }

  // Turbo replaces the prompt element each time the server prompts, so Stimulus
  // connects a new target and this runs again. The server is either waiting for
  // a command or for the answer to a question it asked mid-command; the
  // placeholder should say which.
  promptTargetConnected(element) {
    if (!this.hasInputTarget) return

    const asking = element.dataset.promptType === "argument"
    this.inputTarget.placeholder = asking
      ? (element.dataset.promptText || "Answer").trim()
      : "Command"
  }

  sent(event) {
    if (!event.detail?.success) return

    this.inputTarget.value = ""
    this.inputTarget.focus()
  }

  scrollToLatest() {
    this.transcriptTarget.scrollTop = this.transcriptTarget.scrollHeight
  }

  // New output can mean the map or the nation changed underneath the player,
  // so keep the sidebar panes current. Throttled rather than reloaded per
  // line: fetching either one is a real request against the gateway (the map
  // route in particular writes to the player's file on the Empire server
  // every time it's read), so this keeps well under that route's own rate
  // limit rather than firing once per line of output.
  refreshPanes() {
    if (!this.hasPaneTarget) return

    const elapsed = Date.now() - this.lastPaneReload
    if (elapsed >= this.paneReloadIntervalValue) {
      this.reloadPanesNow()
    } else if (!this.pendingPaneReload) {
      this.pendingPaneReload = setTimeout(
        () => this.reloadPanesNow(),
        this.paneReloadIntervalValue - elapsed
      )
    }
  }

  reloadPanesNow() {
    this.pendingPaneReload = null
    this.lastPaneReload = Date.now()
    this.paneTargets.forEach((frame) => frame.reload())
  }
}
