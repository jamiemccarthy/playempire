import { Controller } from "@hotwired/stimulus"

// How long a question has to have been on screen before an empty line
// answers it. Empire reads an empty answer as no, stop, or skip, and a player
// who double-taps Enter on a command that asks a question should not answer
// it before they have seen it.
const EMPTY_ANSWER_DELAY_MS = 800

// The command input, and the transcript it feeds.
//
// Output never comes back in the response to a submission — it arrives over
// Action Cable, because a command can produce output for a while, and messages
// arrive that nobody asked for. So this clears the field on submit and lets the
// broadcast fill the transcript whenever it gets there.
export default class extends Controller {
  static targets = ["input", "transcript", "prompt", "pane", "form", "sendLabel", "sendButton"]
  static values = {
    paneReloadInterval: { type: Number, default: 6000 },
    // Whether the server is waiting on an answer at the moment the page
    // renders. After that the prompt element is the source of truth, but the
    // panes connect before it does, so the first answer has to come from here.
    asking: { type: Boolean, default: false },
    // The command names this player can see, embedded at render. Tab completes
    // against the same vocabulary the help pane uses, not the bare 183-name
    // table — deity and testing commands never leak to a player's autocomplete.
    commands: { type: Array, default: [] }
  }

  // Runs once, before Stimulus fires connected callbacks for targets already
  // in the DOM — paneTargetConnected() needs paneLoadChain to exist by then,
  // which is earlier than connect() runs.
  initialize() {
    this.paneLoadChain = Promise.resolve()
    this.asking = this.askingValue
  }

  connect() {
    this.lastPaneReload = 0
    this.pendingPaneReload = null
    this.observer = new MutationObserver(() => {
      this.scrollToLatest()
      this.refreshPanes()
    })
    this.observer.observe(this.transcriptTarget, { childList: true })
    this.scrollToLatest()
    this.shortcutToFocus = this.shortcutToFocus.bind(this)
    document.addEventListener("keydown", this.shortcutToFocus)
  }

  disconnect() {
    this.observer?.disconnect()
    if (this.pendingPaneReload) clearTimeout(this.pendingPaneReload)
    document.removeEventListener("keydown", this.shortcutToFocus)
  }

  // When nothing on the page is focused (the cursor is on <body>), Tab and "/"
  // move it to the command line. The listener is on document rather than the
  // shell element, because that state lives on <body>, which is outside the
  // shell. Once any control holds focus, both keys keep their ordinary meaning
  // — Tab steps through focusable elements and "/" types into the field.
  shortcutToFocus(event) {
    if (document.activeElement !== document.body) return
    if (event.key !== "Tab" && event.key !== "/") return
    event.preventDefault()
    this.inputTarget.focus()
  }

  // Frames carry their URL in data-pane-url rather than src, so Turbo doesn't
  // fetch them the instant they connect — this queues each one instead,
  // which keeps the very first page load serialized too.
  paneTargetConnected(frame) {
    if (this.asking) return

    this.queuePaneLoad(frame)
  }

  // Turbo replaces the prompt element each time the server prompts, so Stimulus
  // connects a new target and this runs again. The server is either waiting for
  // a command or for the answer to a question it asked mid-command; the
  // placeholder should say which.
  promptTargetConnected(element) {
    const wasAsking = this.asking
    this.asking = element.dataset.promptType === "argument"
    // The panes could not be read while the question stood, so whatever they
    // show is from before the command that asked it. Refresh now that they can.
    if (wasAsking && !this.asking) this.refreshPanes()

    // Tell the help pane to switch off while the server is mid-question.
    this.element.dispatchEvent(new CustomEvent("command:asking", { detail: { asking: this.asking }, bubbles: true }))

    this.askedAt = this.asking ? Date.now() : null
    this.showAsking(element)
  }

  // The Send area's two states: a new command, or an answer to the question
  // the running command asked. The placeholder carries the short hint for
  // what to type when there is one, else Empire's own question.
  showAsking(prompt) {
    if (this.hasFormTarget) this.formTarget.classList.toggle("pe-command--asking", this.asking)
    const word = this.asking ? "Answer" : "Send"
    if (this.hasSendLabelTarget) this.sendLabelTarget.textContent = word
    if (this.hasSendButtonTarget) this.sendButtonTarget.value = word
    if (!this.hasInputTarget) return

    this.inputTarget.placeholder = this.asking
      ? (prompt.dataset.promptHint || prompt.dataset.promptText || "Answer").trim()
      : "Command"
  }

  // An empty line is only worth sending as an answer: at a command prompt
  // Empire ignores it. As an answer it is sent only once the question has had
  // time to be read (see EMPTY_ANSWER_DELAY_MS). The server checks again that
  // Empire is really waiting for an answer before passing it on.
  submitting(event) {
    if (this.inputTarget.value.trim() !== "") return
    if (this.asking && this.askedAt && Date.now() - this.askedAt >= EMPTY_ANSWER_DELAY_MS) return

    event.preventDefault()
  }

  sent(event) {
    if (!event.detail?.success) return

    this.inputTarget.value = ""
    this.inputTarget.focus()
    // Clear the help pane when the command is sent.
    this.element.dispatchEvent(new CustomEvent("command:input", { detail: { text: "" }, bubbles: true }))
  }

  // Forward input events to the help pane via a custom event, so the help
  // controller (which is a child of this controller's element) can react
  // without needing its own action on the input.
  inputChanged() {
    this.element.dispatchEvent(new CustomEvent("command:input", { detail: { text: this.inputTarget.value }, bubbles: true }))
  }

  // A Tab in the command field completes the first word the way Empire's comtch
  // resolves a prefix: when what's typed is a unique prefix of one visible
  // command and not already the whole name, fill in the rest. A Tab never
  // leaves the field — nothing typed, an ambiguous prefix, or an already-exact
  // word just does nothing. Only the command word (the first token) is
  // completed; the arguments after a space are Empire's to prompt for.
  autocomplete(event) {
    const value = this.inputTarget.value
    // Once a space is present, the first token is done and later tokens are
    // arguments, not commands.
    if (value.includes(" ") || value.trim() === "") {
      event.preventDefault()
      return
    }

    const prefix = value.trim().toLowerCase()
    const matches = this.commandsValue.filter((name) => name.startsWith(prefix))

    // No match, ambiguous, or already the full name: nothing to fill in.
    if (matches.length !== 1 || matches[0].toLowerCase() === prefix) {
      event.preventDefault()
      return
    }

    event.preventDefault()
    this.inputTarget.value = matches[0]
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
    // Both panes are read by sending Empire commands, which the server only
    // accepts at a command prompt. While it is waiting for the answer to a
    // question the player's own command asked, a pane request cannot succeed,
    // so don't make one — promptTargetConnected refreshes once they answer.
    if (this.asking) return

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
    this.paneTargets.forEach((frame) => this.queuePaneLoad(frame))
  }

  // Chains each frame's (re)load after the previous one settles, so the
  // sidebar never has two requests in flight against the gateway at once —
  // whether that's the two panes' first load racing on page connect, or a
  // throttled refresh reloading both.
  queuePaneLoad(frame) {
    this.paneLoadChain = this.paneLoadChain.then(() => this.loadPane(frame))
  }

  loadPane(frame) {
    return new Promise((resolve) => {
      let settled = false
      // A frame that errors out (gateway refusal, network trouble) may never
      // dispatch turbo:frame-load, so this can't wait on it alone — that
      // would wedge every pane load queued after it.
      const giveUp = setTimeout(() => {
        settled = true
        resolve()
      }, 8000)
      frame.addEventListener("turbo:frame-load", () => {
        if (settled) return
        settled = true
        clearTimeout(giveUp)
        resolve()
      }, { once: true })

      if (frame.src) {
        frame.reload()
      } else {
        frame.src = frame.dataset.paneUrl
      }
    })
  }
}
