import { Controller } from "@hotwired/stimulus"

// Plays a game's whole life over the map already on the page (WorldMovie has
// the shape of the data). The movie is fetched the first time someone plays or
// scrubs, and only the sectors that changed are redrawn, so moving about in it
// asks the server for nothing. Coming to rest on a turn loads that turn's
// commands, on a page that shows them.

// A whole movie lasts about this long, within limits on how long one turn may
// show. A turn in which nothing changed goes by faster.
const MOVIE_MS = 40 * 1000
const SLOWEST_TURN_MS = 700
const FASTEST_TURN_MS = 70
const QUIET_SHARE = 0.2
// How long headlines stay when no others follow.
const NEWS_MS = 4000
// A hex that has just flashed doesn't flash again this soon: fast flicker can
// bring on a seizure (D-87).
const FLASH_AGAIN_MS = 1000
const SVG = "http://www.w3.org/2000/svg"

export default class extends Controller {
  static targets = ["map", "units", "mapNames", "news", "play", "slider", "turn", "count", "name", "commands"]
  static values = { url: String, commandsUrl: String, turn: Number }

  connect() {
    this.sectors = new Map()
    this.mapTarget.querySelectorAll(".pe-world__sector").forEach((sector) => {
      this.sectors.set(`${sector.dataset.x},${sector.dataset.y}`, sector)
    })
    this.flashedAt = new Map()
  }

  disconnect() {
    this.pause()
    clearTimeout(this.newsTimer)
  }

  // ── Controls ────────────────────────────────────────────────────────────

  async toggle() {
    if (this.playing) return this.rest()

    this.playing = true
    this.playTarget.textContent = "Pause"
    if (!(await this.load())) return this.pause()
    if (!this.playing) return

    if (this.at === this.frames.length - 1) this.show(0)
    this.wait()
  }

  // The slider is being dragged.
  async scrub() {
    this.pause()
    if (await this.load()) this.show(this.frameFor(Number(this.sliderTarget.value)))
  }

  // The slider was let go.
  async settle() {
    await this.scrub()
    this.rest()
  }

  pause() {
    clearTimeout(this.timer)
    this.playing = false
    this.playTarget.textContent = "Play"
  }

  rest() {
    this.pause()
    if (!this.frames || !this.hasCommandsTarget) return

    this.commandsTarget.src = `${this.commandsUrlValue}?turn=${this.frames[this.at].turn}`
  }

  wait() {
    const { sectors, units, news } = this.frames[this.at]
    const turn = Math.min(SLOWEST_TURN_MS, Math.max(FASTEST_TURN_MS, MOVIE_MS / this.frames.length))
    const quiet = sectors.length === 0 && !units && !news
    this.timer = setTimeout(() => {
      this.show(this.at + 1, { live: true })
      this.at === this.frames.length - 1 ? this.rest() : this.wait()
    }, quiet ? turn * QUIET_SHARE : turn)
  }

  // ── The movie ───────────────────────────────────────────────────────────

  // Resolves to whether there is a movie to show.
  load() {
    this.loading ||= this.fetchMovie()
    return this.loading
  }

  async fetchMovie() {
    try {
      const response = await fetch(this.urlValue, { headers: { Accept: "application/json" } })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)
      const { countries, frames } = await response.json()
      this.countries = countries
      this.frames = frames
      // A country is called by the name it ended with throughout.
      this.element.setAttribute("data-world-map-countries-value", JSON.stringify(countries))
      this.nameTargets.forEach((name) => { name.textContent = countries[name.dataset.country]?.name })
      this.at = this.frameFor(this.turnValue)
      this.drawNames(frames.slice(0, this.at + 1).findLast((frame) => frame.names)?.names || [])
      return frames.length > 0
    } catch {
      this.loading = null
      this.newsTarget.textContent = "The replay didn't load. Try again."
      return false
    }
  }

  // The last frame at or before a turn: a turn can be missing.
  frameFor(turn) {
    return Math.max(0, this.frames.findLastIndex((frame) => frame.turn <= turn))
  }

  // Draws a frame. Each holds only what changed since the one before, so going
  // back means going through them from the first. `live` is for playing on to
  // the next one, when what changed is marked and the news is told.
  show(at, { live = false } = {}) {
    if (at === this.at) return
    const from = at > this.at ? this.at + 1 : 0

    const sectors = new Map()
    let units, names
    for (const frame of this.frames.slice(from, at + 1)) {
      frame.sectors.forEach((sector) => sectors.set(`${sector[0]},${sector[1]}`, sector))
      units = frame.units || units
      names = frame.names || names
    }
    this.at = at
    sectors.forEach((sector, place) => this.drawSector(place, sector, live))
    if (units) this.unitsTarget.replaceChildren(...units.map((unit) => this.unit(unit)))
    if (names) this.drawNames(names)
    this.countSectors()

    const { turn, news } = this.frames[at]
    this.turnTarget.textContent = turn
    this.sliderTarget.value = turn
    this.mapTarget.setAttribute("aria-label", this.mapTarget.getAttribute("aria-label").replace(/\d+$/, turn))
    if (news || !live) this.tell(news || [])
  }

  drawSector(place, [, , glyph, owner, effic, level], live) {
    const sector = this.sectors.get(place)
    if (!sector) return
    const { dataset } = sector
    if (live && Number(dataset.owner) !== owner) this.flash(sector, dataset.owner === "0" ? "claimed" : "battle")

    dataset.glyph = glyph
    dataset.owner = owner
    dataset.effic = effic
    this.color(sector, owner)
    sector.style.setProperty("--pe-level", `${level}%`)
    sector.lastElementChild.textContent = glyph
  }

  // Green for land newly claimed and red for land that changed hands, as on
  // the homepage's map. The CSS fades it.
  flash(sector, kind) {
    const now = performance.now()
    if (now - (this.flashedAt.get(sector) ?? -Infinity) < FLASH_AGAIN_MS) return
    this.flashedAt.set(sector, now)
    delete sector.dataset.flash
    sector.getBoundingClientRect() // so the animation starts afresh
    sector.dataset.flash = kind
  }

  unit([left, top, kind, owner]) {
    const unit = document.createElementNS(SVG, "use")
    unit.setAttribute("href", `#pe-world-${kind}`)
    return this.place(unit, "pe-world__unit", left, top, owner)
  }

  drawNames(names) {
    this.mapNamesTarget.replaceChildren(...names.map(([left, top, owner]) => {
      const name = document.createElementNS(SVG, "text")
      name.textContent = this.countries[owner]?.name
      return this.place(name, "pe-world__name", left, top, owner)
    }))
  }

  place(element, name, left, top, owner) {
    element.setAttribute("class", name)
    element.setAttribute("x", left)
    element.setAttribute("y", top)
    this.color(element, owner)
    return element
  }

  color(element, owner) {
    const color = this.countries[owner]?.color
    color ? element.dataset.color = color : delete element.dataset.color
  }

  countSectors() {
    const held = {}
    this.sectors.forEach(({ dataset }) => { held[dataset.owner] = (held[dataset.owner] || 0) + 1 })
    this.countTargets.forEach((count) => { count.textContent = held[count.dataset.country] || 0 })
  }

  // The turn's headlines, each country's name in the color of its land.
  tell(news) {
    clearTimeout(this.newsTimer)
    this.newsTarget.replaceChildren(...news.map((headline) => {
      const line = document.createElement("span")
      line.append(...headline.map((piece) => {
        if (typeof piece === "string") return piece
        const name = document.createElement("strong")
        name.textContent = this.countries[piece]?.name
        this.color(name, piece)
        return name
      }))
      return line
    }))
    if (news.length > 0) this.newsTimer = setTimeout(() => this.newsTarget.replaceChildren(), NEWS_MS)
  }
}
