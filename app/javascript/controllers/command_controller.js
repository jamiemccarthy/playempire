import { Controller } from "@hotwired/stimulus"

// The command input, and the transcript it feeds.
//
// Output never comes back in the response to a submission — it arrives over
// Action Cable, because a command can produce output for a while, and messages
// arrive that nobody asked for. So this clears the field on submit and lets the
// broadcast fill the transcript whenever it gets there.
export default class extends Controller {
  static targets = ["input", "transcript", "prompt"]

  connect() {
    this.observer = new MutationObserver(() => this.scrollToLatest())
    this.observer.observe(this.transcriptTarget, { childList: true })
    this.scrollToLatest()
  }

  disconnect() {
    this.observer?.disconnect()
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
}
