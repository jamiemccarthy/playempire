import { Controller } from "@hotwired/stimulus"
import { formatMobility } from "empire_mobility"
import { pageCommandHelp } from "command_line_help"

// The command help pane: as the player types, shows what the command expects
// next, worked out in the browser (command_line_help.js) with no request.
// Only `info <topic>` and `help <topic>` ask the server, for the manual page,
// and those wait until typing pauses. When the server is mid-question (the
// page's `asking` state), command hints switch off, because the line being
// typed is an answer, not a command.
export default class extends Controller {
  static targets = ["input", "output"]
  static values = {
    url: String,
    asking: { type: Boolean, default: false }
  }

  initialize() {
    this.debounceTimer = null
    this.debounceMs = 250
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
    // The map checks the typed route against the sectors it shows (see
    // map_interaction_controller.js). Its verdict arrives on its own schedule,
    // before or after this pane's fetch, so it is kept and applied whenever
    // the two are about the same text.
    this.routeProblem = null
    this.onRoute = (event) => {
      this.routeProblem = event.detail
      if (this.lastData && this.lastText === event.detail.text) this.render(this.lastData)
    }
    // A manual link in the pane opens the manual modal at that page instead
    // of leaving the play page (plays/show.html.erb wires command-help:manual
    // to the modal). A modified click still opens a new tab as usual.
    this.onManualClick = (event) => {
      const link = event.target.closest("a[href^='/manual']")
      if (!link || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
      event.preventDefault()
      this.dispatch("manual", { detail: { url: link.getAttribute("href") } })
    }
    if (this.hasOutputTarget) this.outputTarget.addEventListener("click", this.onManualClick)
    document.addEventListener("command:asking", this.onAsking)
    document.addEventListener("command:input", this.onInput)
    document.addEventListener("map:route", this.onRoute)
  }

  disconnect() {
    this.clearTimer()
    if (this.hasOutputTarget) this.outputTarget.removeEventListener("click", this.onManualClick)
    document.removeEventListener("command:asking", this.onAsking)
    document.removeEventListener("command:input", this.onInput)
    document.removeEventListener("map:route", this.onRoute)
  }

  // Called when the command input changes, via the command_controller's
  // custom event.
  onInputChanged(text) {
    this.typed = text
    if (this.asking) return

    this.clearTimer()
    if (!text || !text.trim()) {
      this.clear()
      return
    }

    const data = pageCommandHelp(text)
    if (data?.info) {
      this.debounceTimer = setTimeout(() => this.fetchManual(text), this.debounceMs)
      return
    }
    this.show(text, data)
  }

  // The pane's Open button: the manual at the page for the command being
  // typed, or for the topic of `info <topic>`, or at the index when there is
  // none (or the line is an answer).
  open(event) {
    const url = event.params.indexUrl
    const text = this.asking ? "" : (this.typed || "").trim()
    const data = text ? (this.lastText === this.typed ? this.lastData : pageCommandHelp(this.typed)) : null
    const manual = data?.manual_page
    const page = typeof manual === "string" ? manual : manual?.name?.toLowerCase()
    this.dispatch("manual", { detail: { url: page ? `/manual/${encodeURIComponent(page)}` : url } })
  }

  show(text, data) {
    this.lastData = data
    this.lastText = text
    this.render(data)
  }

  // The manual page for `info <topic>` or `help <topic>`, from the server.
  async fetchManual(text) {
    try {
      const request = new URL(this.urlValue, window.location.origin)
      request.searchParams.set("input", text)
      const response = await fetch(request, { headers: { "Accept": "application/json" } })
      const data = await response.json()
      // Replies can land out of order; only the latest typed text's may render.
      if (text !== this.typed) return
      this.show(text, data)
    } catch (e) {
      // Network errors are not worth showing — the pane just stays empty.
    }
  }

  render(data) {
    if (!data) {
      this.clear()
      return
    }

    // info/help shows a manual page instead of argument hints.
    if (data.info) {
      this.renderManual(data)
      return
    }

    // A word Empire would treat as a typo only because the country is still in
    // sanctuary: the endpoint sends the reason.
    if (data.error && data.hint) {
      this.outputTarget.innerHTML = `<p class="pe-cmdhelp__hint">${this.escape(data.hint)}</p>`
      return
    }

    if (data.error || !data.command) {
      this.clear()
      return
    }

    // An invalid argument shows why in place of its description; the
    // arguments after it are blocked until it is fixed.
    const args = this.withRouteProblem(data.arguments || []).map((arg) => {
      let cls = "pe-cmdhelp__arg"
      if (arg.current) cls += " pe-cmdhelp__arg--current"
      if (arg.invalid) cls += " pe-cmdhelp__arg--invalid"
      if (arg.blocked) cls += " pe-cmdhelp__arg--blocked"
      const opt = arg.optional ? " <span class=\"pe-cmdhelp__opt\">optional</span>" : ""
      const rep = arg.repeatable ? " <span class=\"pe-cmdhelp__rep\">repeatable</span>" : ""
      const desc = arg.invalid && arg.problem
        ? ` <span class="pe-cmdhelp__problem">${this.escape(arg.problem)}</span>`
        : arg.description ? ` <span class="pe-cmdhelp__desc">${this.escape(arg.description)}</span>` : ""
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
      ${this.mobilityLine()}
    `
  }

  // The map's estimate of what the typed route costs (empire_mobility.js),
  // when it has one for this same text.
  mobilityLine() {
    const mobility = this.routeProblem?.text === this.lastText ? this.routeProblem.mobility : null
    if (!mobility) return ""

    const used = `about ${formatMobility(mobility.cost)} of the ${mobility.available} mobility in ${mobility.from}`
    const note = mobility.partial
      ? " so far. The map can't price the rest of the route, so the total will be higher."
      : ". Empire rounds the total up or down when it charges."
    return `<p class="pe-cmdhelp__mobility">This route uses ${this.escape(used)}${this.escape(note)}</p>`
  }

  // The endpoint checks each word's form; only the map knows whether a route
  // crosses sectors the server would refuse. When the map found a problem with
  // this same text and nothing earlier is already invalid, the route argument
  // takes the map's reason and the arguments after it are blocked.
  withRouteProblem(args) {
    const problem = this.routeProblem
    if (!problem?.problem || problem.text !== this.lastText) return args
    if (args.some((arg) => arg.invalid)) return args

    const index = args.findIndex((arg) => arg.name === "PATH" || (arg.alternatives || []).includes("PATH"))
    if (index < 0) return args

    return args.map((arg, i) => ({
      ...arg,
      current: false,
      invalid: i === index,
      problem: i === index ? problem.problem : arg.problem,
      blocked: i > index
    }))
  }

  renderManual(data) {
    if (data.message) {
      this.outputTarget.innerHTML = `<p class="pe-cmdhelp__message">${this.escape(data.message)}</p>`
      return
    }

    if (data.not_found) {
      this.outputTarget.innerHTML = `<p class="pe-cmdhelp__message">No manual page for "${this.escape(data.not_found)}".</p>`
      return
    }

    const page = data.manual_page
    if (!page) {
      this.clear()
      return
    }

    const overlay = page.overlay
      ? `<div class="pe-cmdhelp__overlay">${page.overlay}</div>`
      : ""

    const summary = page.summary
      ? `<p class="pe-cmdhelp__summary">${this.escape(page.summary)}</p>`
      : ""

    const synopsis = page.synopsis
      ? `<pre class="pe-cmdhelp__synopsis"><code>${this.escape(page.synopsis)}</code></pre>`
      : ""

    const seeAlso = page.see_also && page.see_also.length
      ? `<p class="pe-cmdhelp__see-also">See also: ${page.see_also.map(t => `<a href="/manual/${this.escape(t.toLowerCase())}">${this.escape(t)}</a>`).join(", ")}</p>`
      : ""

    const fullLink = `<p class="pe-cmdhelp__full"><a href="/manual/${this.escape(page.name.toLowerCase())}">Full manual page</a></p>`

    this.outputTarget.innerHTML = `
      <div class="pe-cmdhelp__manual-page">
        <div class="pe-cmdhelp__command">
          <code>${this.escape(page.title || page.name)}</code>
          <a class="pe-cmdhelp__manual" href="/manual/${this.escape(page.name.toLowerCase())}">open</a>
        </div>
        ${summary}
        ${synopsis}
        ${overlay}
        <div class="pe-cmdhelp__manual-body">${page.body}</div>
        ${seeAlso}
        ${fullLink}
      </div>
    `
  }

  clear() {
    this.lastData = null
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
