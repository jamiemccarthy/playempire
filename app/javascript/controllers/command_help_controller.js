import { Controller } from "@hotwired/stimulus"

// The command help pane: as the player types, fetches what the command
// expects next and shows it — without sending anything to Empire.
//
// Debounced: a request fires after the player pauses, not on every
// keystroke. When the server is mid-question (the page's `asking` state),
// command hints switch off, because the line being typed is an answer,
// not a command.
export default class extends Controller {
  static targets = ["input", "output"]
  static values = {
    url: String,
    asking: { type: Boolean, default: false }
  }

  initialize() {
    this.debounceTimer = null
    this.debounceMs = 250
    this.lastRequest = 0
    this.asking = this.askingValue
  }

  connect() {
    this.clear()
    // Listen for asking-state and input changes dispatched by command_controller
    // on the command controller's element (the .pe-shell div). These events
    // bubble up to document, so we hear them here regardless of where the
    // help pane sits in the DOM.
    this.onAsking = (event) => {
      this.asking = event.detail.asking
      if (this.asking) this.clear()
    }
    this.onInput = (event) => {
      this.onInputChanged(event.detail.text)
    }
    document.addEventListener("command:asking", this.onAsking)
    document.addEventListener("command:input", this.onInput)
  }

  disconnect() {
    this.clearTimer()
    document.removeEventListener("command:asking", this.onAsking)
    document.removeEventListener("command:input", this.onInput)
  }

  // Called when the command input changes, via the command_controller's
  // custom event.
  onInputChanged(text) {
    if (this.asking) return

    this.clearTimer()
    if (!text || !text.trim()) {
      this.clear()
      return
    }

    this.debounceTimer = setTimeout(() => this.fetchHelp(text), this.debounceMs)
  }

  async fetchHelp(text) {
    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("input", text)

    try {
      const response = await fetch(url, {
        headers: { "Accept": "application/json" }
      })
      const data = await response.json()
      this.render(data)
    } catch (e) {
      // Network errors are not worth showing — the pane just stays empty.
    }
  }

  render(data) {
    if (!data || data.error || !data.command) {
      this.clear()
      return
    }

    const args = (data.arguments || []).map((arg) => {
      const cls = arg.current ? "pe-cmdhelp__arg pe-cmdhelp__arg--current" : "pe-cmdhelp__arg"
      const opt = arg.optional ? " <span class=\"pe-cmdhelp__opt\">optional</span>" : ""
      const rep = arg.repeatable ? " <span class=\"pe-cmdhelp__rep\">repeatable</span>" : ""
      const desc = arg.description ? ` <span class="pe-cmdhelp__desc">${this.escape(arg.description)}</span>` : ""
      const name = arg.type === "choice" && arg.alternatives
        ? arg.alternatives.join(" | ")
        : arg.name
      return `<li class="${cls}"><code>${this.escape(name)}</code>${opt}${rep}${desc}</li>`
    }).join("")

    const manual = data.manual_page
      ? ` <a class="pe-cmdhelp__manual" href="/manual/${this.escape(data.manual_page)}">manual</a>`
      : ""

    this.outputTarget.innerHTML = `
      <div class="pe-cmdhelp__command">
        <code>${this.escape(data.command)}</code>${manual}
      </div>
      ${args ? `<ul class="pe-cmdhelp__args">${args}</ul>` : ""}
    `
  }

  clear() {
    if (this.hasOutputTarget) {
      this.outputTarget.innerHTML = ""
    }
  }

  clearTimer() {
    if (this.debounceTimer) {
      clearTimeout(this.debounceTimer)
      this.debounceTimer = null
    }
  }

  escape(text) {
    const div = document.createElement("div")
    div.textContent = text
    return div.innerHTML
  }
}
