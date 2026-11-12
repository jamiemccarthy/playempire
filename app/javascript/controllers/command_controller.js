import { Controller } from "@hotwired/stimulus"
import { matchingCommands, pageCatalog, pageStanding } from "command_line_help"

// How long a question has to have been on screen before an empty line
// answers it. Empire reads an empty answer as no, stop, or skip, and a player
// who double-taps Enter on a command that asks a question should not answer
// it before they have seen it.
const EMPTY_ANSWER_DELAY_MS = 800

// How many command lines the field remembers; the server embeds the same
// number (Command::HISTORY_LIMIT).
const HISTORY_LIMIT = 100

// The command input, and the transcript it feeds.
//
// Output never comes back in the response to a submission — it arrives over
// Action Cable, because a command can produce output for a while, and messages
// arrive that nobody asked for. So this clears the field on submit and lets the
// broadcast fill the transcript whenever it gets there.
export default class extends Controller {
  static targets = ["input", "transcript", "prompt", "pane", "form", "sendLabel", "sendButton", "emptyOnly"]
  static values = {
    paneReloadInterval: { type: Number, default: 6000 },
    // Whether the server is waiting on an answer at the moment the page
    // renders. After that the prompt element is the source of truth, but the
    // panes connect before it does, so the first answer has to come from here.
    asking: { type: Boolean, default: false },
    // The command names this player can see, embedded at render. Tab completes
    // against the same vocabulary the help pane uses, not the bare 183-name
    // table — deity and testing commands never leak to a player's autocomplete.
    // This player's recent command lines in this game, oldest first, embedded
    // at render. Up and down in the field step through them; lines sent during
    // the page's life are appended as they go.
    history: { type: Array, default: [] }
  }

  // Runs once, before Stimulus fires connected callbacks for targets already
  // in the DOM — paneTargetConnected() needs paneLoadChain to exist by then,
  // which is earlier than connect() runs.
  initialize() {
    this.paneLoadChain = Promise.resolve()
    // Per pane: the wait before retrying a first load that failed, and its timer.
    this.paneRetries = new Map()
    // Per pane: refreshes refused by the pane's rate limit in a row, and the
    // timer that tries again.
    this.paneRefusals = new Map()
    this.asking = this.askingValue
    this.history = [...this.historyValue]
    this.resetHistoryStepping()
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
    this.onVisibilityChange = this.onVisibilityChange.bind(this)
    document.addEventListener("visibilitychange", this.onVisibilityChange)
  }

  disconnect() {
    this.observer?.disconnect()
    if (this.pendingPaneReload) clearTimeout(this.pendingPaneReload)
    for (const { timer } of this.paneRetries.values()) clearTimeout(timer)
    for (const { timer } of this.paneRefusals.values()) clearTimeout(timer)
    document.removeEventListener("keydown", this.shortcutToFocus)
    document.removeEventListener("visibilitychange", this.onVisibilityChange)
  }

  // A page in a background tab skips its pane refreshes, so two open play
  // pages don't share one country's pane reads between them, and catches up
  // once when it is shown again.
  onVisibilityChange() {
    if (document.visibilityState !== "visible" || !this.panesStale) return
    this.panesStale = false
    this.refreshPanes()
  }

  // Whether a pane refresh has to wait. Mid-question it can't succeed, and the
  // answer's prompt refreshes every pane; a hidden page refreshes when shown.
  panesMustWait() {
    if (this.asking) return true
    if (document.visibilityState === "hidden") {
      this.panesStale = true
      return true
    }
    return false
  }

  // On the play page the keyboard belongs to the command field. A key pressed
  // while focus is anywhere else goes into the field: a printable character or
  // Backspace edits it at its cursor, up and down step through the command
  // history, left and right move the cursor. The listener is on document so it
  // sees keys pressed after a click on the map, a pane or a button.
  //
  // The key is left alone when:
  //  - a modal dialog is open (showModal; the inline Nation and Map panes are
  //    not modal), or another text field holds focus;
  //  - Ctrl, Cmd or Alt is held, so copy, find and browser shortcuts work;
  //  - Tab, Enter or Space is pressed on a focused button, link or checkbox,
  //    so the page can be used from the keyboard alone;
  //  - it is anything else: Page Up and Page Down, Home and End, Escape.
  // The one exception to "focus elsewhere" is Tab with nothing focused (the
  // cursor is on <body>), which moves to the field.
  //
  // The key is inserted explicitly, with the browser's own handling cancelled,
  // so the character is neither lost nor typed twice whichever browser decides
  // whether focusing during keydown carries the keystroke.
  shortcutToFocus(event) {
    if (event.defaultPrevented || event.isComposing) return
    if (event.ctrlKey || event.metaKey || event.altKey) return
    if (document.querySelector("dialog:modal")) return

    const active = document.activeElement
    if (active === this.inputTarget) return

    if (active === document.body && event.key === "Tab") {
      event.preventDefault()
      this.inputTarget.focus()
      return
    }

    if (this.isTextEntry(active)) return
    if (["Tab", "Enter", " "].includes(event.key) && this.isActivatable(active)) return

    const typed = event.key.length === 1
    const arrow = ["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"].includes(event.key)
    if (!typed && event.key !== "Backspace" && !(arrow && !event.shiftKey)) return

    event.preventDefault()
    const field = this.inputTarget
    field.focus()

    switch (event.key) {
      case "ArrowUp":
        this.historyBack()
        break
      case "ArrowDown":
        this.historyForward()
        break
      case "ArrowLeft":
        this.moveCursor(field, field.selectionStart === field.selectionEnd ? field.selectionStart - 1 : field.selectionStart)
        break
      case "ArrowRight":
        this.moveCursor(field, field.selectionStart === field.selectionEnd ? field.selectionEnd + 1 : field.selectionEnd)
        break
      case "Backspace":
        this.backspace(field)
        break
      default:
        field.setRangeText(event.key, field.selectionStart, field.selectionEnd, "end")
        field.dispatchEvent(new Event("input", { bubbles: true }))
    }
  }

  isTextEntry(element) {
    if (!element) return false
    if (element.isContentEditable || ["TEXTAREA", "SELECT"].includes(element.tagName)) return true

    return element.tagName === "INPUT" && !/^(button|submit|reset|image|checkbox|radio|range|file|color)$/i.test(element.type)
  }

  isActivatable(element) {
    return Boolean(element?.closest("button, a[href], summary, input"))
  }

  moveCursor(field, position) {
    const clamped = Math.max(0, Math.min(field.value.length, position))
    field.setSelectionRange(clamped, clamped)
  }

  backspace(field) {
    const start = field.selectionStart
    const end = field.selectionEnd
    if (start === end && start === 0) return

    field.setRangeText("", start === end ? start - 1 : start, end, "end")
    field.dispatchEvent(new Event("input", { bubbles: true }))
  }

  // Up in the field recalls the previous command line; the first step saves
  // what was being typed so that down past the newest can bring it back.
  historyBack(event) {
    event?.preventDefault()
    if (this.history.length === 0) return

    if (this.historyIndex === null) {
      this.draft = this.inputTarget.value
      this.historyIndex = this.history.length
    }
    if (this.historyIndex === 0) return

    this.historyIndex -= 1
    this.showHistoryLine(this.history[this.historyIndex])
  }

  historyForward(event) {
    event?.preventDefault()
    if (this.historyIndex === null) return

    this.historyIndex += 1
    if (this.historyIndex >= this.history.length) {
      const draft = this.draft
      this.resetHistoryStepping()
      this.showHistoryLine(draft)
    } else {
      this.showHistoryLine(this.history[this.historyIndex])
    }
  }

  showHistoryLine(text) {
    this.inputTarget.value = text
    this.moveCursor(this.inputTarget, text.length)
    this.inputChanged()
  }

  resetHistoryStepping() {
    this.historyIndex = null
    this.draft = ""
  }

  // An aid's button fills the field and leaves sending to the player (D-57):
  // data-action="command#prefill" data-command-text-param="designate 2,0 ".
  // It replaces whatever was typed, the way picking a history line does.
  prefill({ params: { text } }) {
    this.resetHistoryStepping()
    this.showHistoryLine(String(text ?? ""))
    this.inputTarget.focus()
  }

  // "Messages pane" in the transcript (EmpireHelper) opens that pane's modal,
  // which listens for this event on window (plays/show.html.erb).
  openMessages() {
    window.dispatchEvent(new CustomEvent("messages:open"))
  }

  // Frames carry their URL in data-pane-url rather than src, so Turbo doesn't
  // fetch them the instant they connect — this queues each one instead,
  // which keeps the very first page load serialized too.
  paneTargetConnected(frame) {
    // A response with no matching frame (a refusal, an error page, a
    // rate-limit page) would otherwise replace the pane with Turbo's
    // "Content missing"; the pane keeps what it showed instead.
    frame.addEventListener("turbo:frame-missing", (event) => event.preventDefault())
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
    this.syncEmptyOnly()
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
    if (this.inputTarget.value.trim() !== "" ||
        (this.asking && this.askedAt && Date.now() - this.askedAt >= EMPTY_ANSWER_DELAY_MS)) {
      // Remember what kind of line this was now: the next prompt may arrive
      // before the response to this submission does.
      this.submission = { line: this.inputTarget.value.trim(), answer: this.asking }
      // The previous refusal no longer applies to what is being sent now.
      const status = document.getElementById("command-status")
      if (status) status.textContent = ""
      return
    }

    event.preventDefault()
  }

  sent(event) {
    if (!event.detail?.success) return

    this.rememberSubmission()
    this.inputTarget.value = ""
    this.inputTarget.focus()
    this.syncEmptyOnly()
    // Clear the help pane when the command is sent.
    this.element.dispatchEvent(new CustomEvent("command:input", { detail: { text: "" }, bubbles: true }))
  }

  // A command line joins the history; an answer to a question does not. A line
  // identical to the newest one is not added twice.
  rememberSubmission() {
    const { line, answer } = this.submission || {}
    this.submission = null
    this.resetHistoryStepping()
    if (answer || !line) return
    if (this.history[this.history.length - 1] === line) return

    this.history.push(line)
    if (this.history.length > HISTORY_LIMIT) this.history.shift()
  }

  // Forward input events to the help pane via a custom event, so the help
  // controller (which is a child of this controller's element) can react
  // without needing its own action on the input.
  inputChanged() {
    this.syncEmptyOnly()
    this.element.dispatchEvent(new CustomEvent("command:input", { detail: { text: this.inputTarget.value }, bubbles: true }))
  }

  // A button that fills in a whole command (the budget pane's Reload) is
  // clickable only while the field is empty, so it never replaces what the
  // player is typing, and not while a question is open, where the line it
  // fills in would be sent as the answer. Its pane is replaced over the
  // stream, so a new one is set as it connects.
  emptyOnlyTargetConnected(button) {
    this.syncEmptyOnly([ button ])
  }

  syncEmptyOnly(buttons = this.emptyOnlyTargets) {
    // The prompt can connect before the field does, on the first render.
    const typed = this.hasInputTarget ? this.inputTarget.value : ""
    const usable = typed === "" && !this.asking
    for (const button of buttons) button.disabled = !usable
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
    // The commands this country can see now, from the page's command help
    // catalog, so a `break` widens them without a reload.
    const catalog = pageCatalog()
    const matches = catalog ? matchingCommands(catalog, prefix, pageStanding()).map((command) => command.name) : []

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
    // The panes are read by sending Empire commands, which the server only
    // accepts at a command prompt. While it is waiting for the answer to a
    // question the player's own command asked, a pane request cannot succeed,
    // so don't make one — promptTargetConnected refreshes once they answer.
    if (this.panesMustWait()) return

    const elapsed = Date.now() - this.lastPaneReload
    if (elapsed >= this.paneReloadIntervalValue) {
      this.reloadPanesNow()
    } else if (!this.pendingPaneReload) {
      this.pendingPaneReload = setTimeout(() => {
        this.pendingPaneReload = null
        if (!this.panesMustWait()) this.reloadPanesNow()
      }, this.paneReloadIntervalValue - elapsed)
    }
  }

  // A refresh after output starts each pane's count of refused refreshes
  // again, and replaces any retry of one still waiting.
  reloadPanesNow() {
    this.pendingPaneReload = null
    this.lastPaneReload = Date.now()
    for (const { timer } of this.paneRefusals.values()) clearTimeout(timer)
    this.paneRefusals.clear()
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
    // A pane marked data-pane-once is read a single time, not on every refresh.
    if (frame.dataset.paneOnce !== undefined && frame.src) return Promise.resolve()

    return new Promise((resolve) => {
      let settled = false
      // Seconds to wait before trying again, when the pane's rate limit
      // refused this read (429 with Retry-After).
      let refusedFor = null
      // A response with no matching frame ends the request too
      // (paneTargetConnected keeps the pane's content).
      const missing = () => setTimeout(settle)
      const settle = () => {
        if (settled) return
        settled = true
        clearTimeout(giveUp)
        frame.removeEventListener("turbo:frame-missing", missing)
        this.notePaneOutcome(frame, refusedFor)
        resolve()
      }
      // A frame that errors out (gateway refusal, network trouble) may never
      // dispatch turbo:frame-load, so this can't wait on it alone — that
      // would wedge every pane load queued after it.
      const giveUp = setTimeout(settle, 8000)
      frame.addEventListener("turbo:frame-missing", missing)
      frame.addEventListener("turbo:frame-load", settle, { once: true })
      frame.addEventListener("turbo:fetch-request-error", settle, { once: true })

      if (frame.src) {
        frame.reload()
      } else {
        frame.src = frame.dataset.paneUrl
      }
      // An empty 204 (the server leaving the pane as it is) ends the request
      // with no frame-load; the fetch finishing is enough to know. So does a
      // 429 from the pane's rate limit, which says how long to wait before
      // trying again.
      frame.addEventListener("turbo:before-fetch-response", (event) => {
        const response = event.detail.fetchResponse.response
        if (response.status === 204) setTimeout(settle)
        if (response.status === 429) {
          const wait = parseInt(response.headers.get("Retry-After"), 10)
          if (wait > 0) refusedFor = wait
          setTimeout(settle)
        }
      }, { once: true })
    })
  }

  // A pane still showing only its first "Loading…" after a load attempt never
  // got its content (a refused or failed request, or a reply leaving it as it
  // was). Rather than leave it loading forever, it says so and tries again,
  // waiting longer each time, up to PANE_RETRY_MAX_MS, at most
  // PANE_RETRY_LIMIT times. After that it waits for the refresh that follows
  // the player's next command. A pane that has loaded once keeps that content
  // through a failed refresh.
  static PANE_RETRY_FIRST_MS = 15000
  static PANE_RETRY_MAX_MS = 120000
  static PANE_RETRY_LIMIT = 5

  notePaneOutcome(frame, refusedFor = null) {
    if (refusedFor) return this.retryRefusedPane(frame, refusedFor)

    const placeholder = frame.querySelector(".pe-shell__pane-loading")
    const retry = this.paneRetries.get(frame)
    if (!placeholder) {
      if (retry) clearTimeout(retry.timer)
      this.paneRetries.delete(frame)
      return
    }

    if (retry?.timer) clearTimeout(retry.timer)
    const attempts = retry?.attempts ?? 0
    if (attempts >= this.constructor.PANE_RETRY_LIMIT) {
      placeholder.textContent = "Couldn't be read. It will be tried again after your next command."
      this.paneRetries.set(frame, { ...retry, timer: null })
      return
    }

    placeholder.textContent = "Couldn't be read just now. Trying again shortly."
    const wait = retry ? Math.min(retry.wait * 2, this.constructor.PANE_RETRY_MAX_MS) : this.constructor.PANE_RETRY_FIRST_MS
    const timer = setTimeout(() => {
      // Mid-question, a pane read can't succeed; the answer's prompt
      // refreshes every pane anyway. Waiting out a question isn't a retry.
      if (this.asking) {
        this.paneRetries.set(frame, { wait, timer: null, attempts })
        return this.notePaneOutcome(frame)
      }
      this.paneRetries.set(frame, { wait, timer: null, attempts: attempts + 1 })
      this.queuePaneLoad(frame)
    }, wait)
    this.paneRetries.set(frame, { wait, timer, attempts })
  }

  // A read the pane's rate limit refused is tried again once its Retry-After
  // has passed, whether or not the pane has loaded before, so a refused
  // refresh doesn't leave the map showing what it showed before the command.
  // At most PANE_REFUSED_LIMIT times in a row; after that the pane waits for
  // the refresh that follows the next output. Like the first-load retry, this
  // is bounded recovery from a failure, not a timer (D-18).
  static PANE_REFUSED_LIMIT = 6

  retryRefusedPane(frame, seconds) {
    const firstLoad = this.paneRetries.get(frame)
    if (firstLoad?.timer) clearTimeout(firstLoad.timer)
    const earlier = this.paneRefusals.get(frame)
    if (earlier?.timer) clearTimeout(earlier.timer)

    const count = (earlier?.count ?? 0) + 1
    const placeholder = frame.querySelector(".pe-shell__pane-loading")
    if (count > this.constructor.PANE_REFUSED_LIMIT) {
      if (placeholder) placeholder.textContent = "Couldn't be read. It will be tried again after your next command."
      this.paneRefusals.set(frame, { count, timer: null })
      return
    }

    if (placeholder) placeholder.textContent = "Couldn't be read just now. Trying again shortly."
    const timer = setTimeout(() => {
      this.paneRefusals.set(frame, { count, timer: null })
      if (!this.panesMustWait()) this.queuePaneLoad(frame)
    }, seconds * 1000)
    this.paneRefusals.set(frame, { count, timer })
  }
}
