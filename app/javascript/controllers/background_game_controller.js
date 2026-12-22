import { Controller } from "@hotwired/stimulus"
import { BackgroundGame, FEWEST_COLUMNS, FEWEST_ROWS, MAJOR_NEWS, STEPS_PER_SECOND, URGENT_NEWS } from "background_game"

// Draws the pretend game of Empire behind the homepage (D-87). The rules are
// in background_game.js; this turns each step into hexes on one canvas, shows
// the news and marks where it happened, and starts another game when one ends.
//
// Only the hexes that changed are redrawn, and nothing runs while the tab is
// hidden. A visitor who prefers reduced motion gets a still map, from partway
// through a game.

const STEP_MS = 1000 / STEPS_PER_SECOND
const FLASH_MS = { explored: 1400, battle: 1100 }
// How strongly a flash colors its hex at its brightest, from 0 to 1.
const FLASH_STRENGTH = { explored: 0.32, battle: 0.5 }
// Flashes fade smoothly enough at this rate, for a third of the drawing.
const FRAME_MS = 50
// How long a headline stays when another is waiting: long enough to read, and
// longer for major news. Minor news makes way for major news sooner, and any
// news for urgent news at once. With nothing waiting, a headline fades after
// NEWS_LASTS_MS.
const NEWS_MS = 2600
const MAJOR_NEWS_MS = 4000
const MINOR_GIVES_WAY_MS = 1000
const NEWS_LASTS_MS = 5000
// The size of a marker, in hexes. A nuclear strike lays waste to a hex and
// the six around it, and its marker stands well clear of them.
const MARKER_SIZE = 1.8
const STRIKE_MARKER_SIZE = 5
// Where the first game is when the page opens, so there is something to see.
const OPENING_STEP = 10 * STEPS_PER_SECOND
// How long the finished map stays up, and how long the CSS takes to fade it.
const LINGER_MS = 5000
const FADE_MS = 1600
// How long the winner's land takes to brighten, once the game is over.
const BRIGHTEN_MS = 1500
const STILL_STEP = 75 * STEPS_PER_SECOND

const SMALLEST_HEX = 14
const MOST_COLUMNS = 64
// Which way each of a sector's neighbors lies, in the order the game lists
// them: left, right, then the two above and the two below.
const HEADINGS = [Math.PI, 0, -Math.PI * 2 / 3, -Math.PI / 3, Math.PI * 2 / 3, Math.PI / 3]
// A plane's outline as [forward, sideways] points, with swept wings and a tail.
const PLANE = [
  [8, 0], [5.5, 1], [2, 1], [-2, 8], [-4, 8], [-2, 1], [-5.5, 1], [-7, 3.5], [-8, 3.5], [-7, 0],
  [-8, -3.5], [-7, -3.5], [-5.5, -1], [-2, -1], [-4, -8], [-2, -8], [2, -1], [5.5, -1]
]
const SVG = "http://www.w3.org/2000/svg"

export default class extends Controller {
  static targets = ["map", "canvas", "treaty", "news"]

  connect() {
    this.reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)")
    this.restart = () => this.start()
    this.visibilityChanged = () => (document.hidden ? this.pause() : this.resume())
    this.resized = () => {
      clearTimeout(this.resizeTimer)
      this.resizeTimer = setTimeout(() => { if (this.outgrown()) this.start() }, 300)
    }
    this.reducedMotion.addEventListener("change", this.restart)
    document.addEventListener("visibilitychange", this.visibilityChanged)
    window.addEventListener("resize", this.resized)

    this.start({ opening: true })
    // The canvas doesn't wait for the page's font, so draw again once it's in.
    document.fonts?.load(`12px ${this.token("--pe-font-mono")}`).then(() => { if (this.game) this.drawAll() }, () => {})
  }

  disconnect() {
    this.pause()
    clearTimeout(this.resizeTimer)
    this.reducedMotion.removeEventListener("change", this.restart)
    document.removeEventListener("visibilitychange", this.visibilityChanged)
    window.removeEventListener("resize", this.resized)
    this.game = null
  }

  // ── Running ─────────────────────────────────────────────────────────────

  // `opening` is for the first game after the page loads, which is a quick one
  // already under way.
  start({ opening = false } = {}) {
    this.pause()
    this.fitToWindow()
    this.readColors()
    this.game = new BackgroundGame({
      seed: Math.floor(Math.random() * 2 ** 32), columns: this.columns, rows: this.rows, quick: opening
    })
    this.flashes = new Map()
    this.headlines = []
    this.hideNews()
    this.showTreaty()
    this.markers().forEach((marker) => marker.remove())
    this.sinceStep = 0
    this.sinceOver = 0

    const startAt = this.reducedMotion.matches ? STILL_STEP : (opening ? OPENING_STEP : 0)
    while (!this.game.over && this.game.now < startAt) this.game.step()
    this.drawAll()
    this.mapTarget.classList.add("is-shown")
    this.resume()
  }

  resume() {
    if (this.frame || !this.game || document.hidden || this.reducedMotion.matches) return
    this.lastFrame = performance.now()
    const run = (time) => {
      this.frame = requestAnimationFrame(run)
      const elapsed = time - this.lastFrame
      if (elapsed < FRAME_MS) return
      this.lastFrame = time
      // A page that stalls picks up where it was, without racing to catch up.
      this.advance(Math.min(elapsed, STEP_MS))
    }
    this.frame = requestAnimationFrame(run)
  }

  pause() {
    cancelAnimationFrame(this.frame)
    this.frame = null
  }

  advance(elapsed) {
    const redraw = new Set()
    this.sinceStep += elapsed
    if (this.sinceStep >= STEP_MS && !this.game.over) {
      this.sinceStep -= STEP_MS
      const { changed, flashes, news } = this.game.step()
      changed.forEach((at) => redraw.add(at))
      flashes.forEach(({ at, kind }) => this.flashes.set(at, { kind, age: 0 }))
      this.headlines.push(...news)
    }
    this.flashes.forEach((flash, at) => {
      flash.age += elapsed
      if (flash.age >= FLASH_MS[flash.kind]) this.flashes.delete(at)
      redraw.add(at)
    })
    redraw.forEach((at) => this.draw(at))
    this.showTreaty()
    this.showNews(elapsed)
    if (this.game.over) this.wait(elapsed)
  }

  showNews(elapsed) {
    this.newsAge += elapsed
    const next = this.nextHeadline()
    if (!next) {
      if (this.headline && this.newsAge >= NEWS_LASTS_MS) this.hideNews()
      return
    }
    this.headline = next
    this.newsAge = 0
    this.newsTarget.replaceChildren(...this.tintNames(next.text))
    this.newsTarget.classList.add("is-shown")
    this.mark([next.at], next.kind === "warhead" ? "strike" : "news")
  }

  // The notice stays for as long as the game says it is true.
  showTreaty() {
    const { notice } = this.game
    if (notice === this.notice) return
    this.notice = notice
    this.treatyTarget.classList.toggle("is-shown", notice !== null)
    if (!notice) return
    this.treatyTarget.replaceChildren(...this.tintNames(notice.text))
    this.mark(notice.places, "treaty")
  }

  // Far more happens than anyone could read. The most important headline
  // waiting is next: of minor news the newest, and the rest is dropped, while
  // major news waits its turn. Returns null until the one showing has had its
  // time.
  nextHeadline() {
    if (this.headlines.length === 0) return null
    const top = Math.max(...this.headlines.map(({ importance }) => importance))
    const best = this.headlines.filter(({ importance }) => importance === top)
    const next = top === MAJOR_NEWS ? best[0] : best.at(-1)

    if (this.headline && top < URGENT_NEWS) {
      const showing = this.headline.importance >= MAJOR_NEWS ? MAJOR_NEWS_MS
        : (top >= MAJOR_NEWS ? MINOR_GIVES_WAY_MS : NEWS_MS)
      if (this.newsAge < showing) return null
    }
    this.headlines = this.headlines.filter((other) => other !== next && other.importance >= MAJOR_NEWS)
    if (next.kind === "over") this.headlines = []
    return next
  }

  // The words stay in place while the CSS fades them.
  hideNews() {
    this.headline = null
    this.newsAge = 0
    this.newsTarget.classList.remove("is-shown")
  }

  // Draws a marker around each place, in place of the last of its kind: "news",
  // "treaty" or "strike". They are new elements each time, so that the CSS
  // animation starts afresh.
  mark(places, kind) {
    this.markers(kind).forEach((marker) => marker.remove())
    const radius = this.size * (kind === "strike" ? STRIKE_MARKER_SIZE : MARKER_SIZE)
    places.forEach((at) => {
      const { x, y } = this.centerOf(at)
      const marker = document.createElementNS(SVG, "svg")
      marker.setAttribute("class", `pe-background-game__marker pe-background-game__marker--${kind}`)
      marker.setAttribute("viewBox", "-1.05 -1.05 2.1 2.1")
      const polygon = document.createElementNS(SVG, "polygon")
      polygon.setAttribute("points", this.corners(0, 0, 1).map((corner) => corner.join(",")).join(" "))
      marker.append(polygon)
      Object.assign(marker.style, {
        left: `${x - radius}px`, top: `${y - radius}px`, width: `${radius * 2}px`, height: `${radius * 2}px`
      })
      const layer = kind === "strike" ? this.element : this.mapTarget
      layer.append(marker)
    })
  }

  markers(kind = null) {
    return this.element.querySelectorAll(`.pe-background-game__marker${kind ? `--${kind}` : ""}`)
  }

  // The headline with each country's name in the color of its land, which is
  // how a visitor knows which island is which.
  tintNames(headline) {
    const names = this.game.countries.map((country) => country.name)
    return headline.split(new RegExp(`(${names.join("|")})`)).map((text) => {
      const country = names.indexOf(text)
      if (country < 0) return document.createTextNode(text)
      const name = document.createElement("span")
      name.textContent = text
      name.style.color = `var(--pe-background-game-country-${country + 1})`
      return name
    })
  }

  // After the last step: brighten the winner's land, leave the map up a while,
  // fade it, start another.
  wait(elapsed) {
    const brightening = this.sinceOver < BRIGHTEN_MS
    this.sinceOver += elapsed
    if (brightening) {
      this.game.sectors.forEach(({ owner }, at) => { if (owner === this.game.winner) this.draw(at) })
    }
    if (this.sinceOver >= LINGER_MS) {
      for (const part of [this.mapTarget, this.treatyTarget, this.newsTarget]) part.classList.remove("is-shown")
    }
    if (this.sinceOver >= LINGER_MS + FADE_MS) this.start()
  }

  // ── Drawing ─────────────────────────────────────────────────────────────

  // Enough hexes to cover the window and run off every edge.
  fitToWindow() {
    this.width = window.innerWidth
    this.height = window.innerHeight
    this.size = Math.max(SMALLEST_HEX, this.width / (MOST_COLUMNS * Math.sqrt(3)))
    this.across = this.size * Math.sqrt(3)
    this.down = this.size * 1.5
    this.columns = Math.max(FEWEST_COLUMNS, Math.ceil(this.width / this.across) + 1)
    this.rows = Math.max(FEWEST_ROWS, Math.ceil(this.height / this.down) + 1)
    this.rows += this.rows % 2

    const scale = Math.min(window.devicePixelRatio || 1, 2)
    const canvas = this.canvasTarget
    canvas.width = Math.round(this.width * scale)
    canvas.height = Math.round(this.height * scale)
    canvas.style.width = `${this.width}px`
    canvas.style.height = `${this.height}px`
    this.pen = canvas.getContext("2d")
    this.pen.scale(scale, scale)
    this.pen.textAlign = "center"
    this.pen.textBaseline = "middle"
  }

  // A phone's address bar sliding away changes the height a little, which
  // isn't worth a new game.
  outgrown() {
    return window.innerWidth !== this.width || Math.abs(window.innerHeight - this.height) > 120
  }

  token(name) { return getComputedStyle(document.documentElement).getPropertyValue(name).trim() }

  readColors() {
    const color = (name) => this.parseColor(this.token(name))
    this.colors = {
      sea: color("--pe-surface-base"),
      line: color("--pe-background-game-line"),
      land: color("--pe-background-game-land"),
      countries: [1, 2, 3, 4].map((n) => color(`--pe-background-game-country-${n}`)),
      explored: color("--pe-background-game-explored"),
      battle: color("--pe-background-game-battle")
    }
    this.font = this.token("--pe-font-mono")
  }

  // The canvas turns any solid CSS color into #rrggbb.
  parseColor(css) {
    this.pen.fillStyle = css
    return [1, 3, 5].map((i) => parseInt(this.pen.fillStyle.slice(i, i + 2), 16))
  }

  // `amount` of `over` painted on `under`.
  mix(under, over, amount) { return under.map((u, i) => Math.round(u + (over[i] - u) * amount)) }
  css(color) { return `rgb(${color.join(" ")})` }

  drawAll() { this.game.sectors.forEach((_, at) => this.draw(at)) }

  draw(at) {
    const { pen, colors, game } = this
    const sector = game.sectors[at]
    const { x, y } = this.centerOf(at)
    const built = sector.efficiency / 100
    const country = colors.countries[sector.owner]
    const sea = sector.glyph === "."

    let fill = colors.sea
    let ink = colors.line
    if (country) {
      const won = sector.owner === game.winner ? Math.min(this.sinceOver / BRIGHTEN_MS, 1) : 0
      fill = this.mix(colors.sea, country, 0.1 + 0.08 * built + 0.24 * won)
      ink = this.mix(colors.sea, country, 0.35 + 0.4 * built + (0.65 - 0.4 * built) * won)
    } else if (!sea) {
      fill = this.mix(colors.sea, colors.land, 0.07)
      ink = this.mix(colors.sea, colors.land, 0.45)
    }
    const flash = this.flashes.get(at)
    if (flash) {
      const left = 1 - flash.age / FLASH_MS[flash.kind]
      fill = this.mix(fill, colors[flash.kind], FLASH_STRENGTH[flash.kind] * left)
    }

    this.traceHex(x, y)
    pen.fillStyle = this.css(fill)
    pen.fill()
    pen.strokeStyle = this.css(this.mix(colors.sea, colors.line, 0.55))
    pen.stroke()

    const plane = game.planeAt(at)
    if (plane) return this.drawPlane(plane, x, y)
    const ship = game.shipAt(at)
    if (ship) return this.drawShip(ship, x, y)
    pen.fillStyle = this.css(ink)
    pen.font = `${this.size * 0.9}px ${this.font}`
    pen.fillText(sector.glyph, x, y)
  }

  traceHex(x, y) {
    this.pen.beginPath()
    this.corners(x, y, this.size).forEach((corner) => this.pen.lineTo(...corner))
    this.pen.closePath()
  }

  corners(x, y, size) {
    return [0, 1, 2, 3, 4, 5].map((corner) => {
      const angle = (Math.PI / 3) * corner + Math.PI / 6
      return [x + size * Math.cos(angle), y + size * Math.sin(angle)]
    })
  }

  centerOf(at) { return { x: this.game.position(at).x * this.across, y: this.game.row(at) * this.down } }

  // Seen from above, pointing the way it is going.
  drawPlane(plane, x, y) {
    const { pen } = this
    const unit = this.size / 14
    pen.save()
    pen.translate(x, y)
    pen.rotate(HEADINGS[plane.heading])
    pen.fillStyle = this.css(this.mix(this.colors.sea, this.colors.countries[plane.country], 0.95))
    pen.beginPath()
    for (const [forward, side] of PLANE) pen.lineTo(forward * unit, side * unit)
    pen.fill()
    pen.restore()
  }

  // A hull seen from the side, with a shape above it for the kind of ship:
  // two holds, one funnel, two funnels, or a submarine's tower and no deck.
  drawShip(ship, x, y) {
    const { pen } = this
    const unit = this.size / 14
    const block = (left, top, width, height) =>
      pen.fillRect(x + left * unit, y + top * unit, width * unit, height * unit)

    pen.fillStyle = this.css(this.mix(this.colors.sea, this.colors.countries[ship.country], 0.85))
    if (ship.kind === "submarine") {
      block(-6, 1, 12, 2.5)
      block(-1.5, -2, 3, 3)
      return
    }
    pen.beginPath()
    pen.moveTo(x - 7.5 * unit, y + unit)
    pen.lineTo(x + 7.5 * unit, y + unit)
    pen.lineTo(x + 5 * unit, y + 4.5 * unit)
    pen.lineTo(x - 5 * unit, y + 4.5 * unit)
    pen.fill()
    if (ship.kind === "transport") { block(-5, -2, 4, 2.5); block(1, -2, 4, 2.5) }
    if (ship.kind === "destroyer") { block(-3, -1.5, 6, 2); block(-1, -5, 2, 4) }
    if (ship.kind === "battleship") { block(-4.5, -2, 9, 2.5); block(-3.5, -5.5, 2, 4); block(1.5, -5.5, 2, 4) }
  }
}
