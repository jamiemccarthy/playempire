// The small pretend game of Empire that plays behind the homepage (D-87).
//
// This file is only the rules: it makes a map, then moves the game on one step
// at a time. It draws nothing, reads no clock and asks the server for nothing,
// and the same seed on the same size of map always plays the same game, so a
// spec can play a whole one at once. background_game_controller.js draws it.
//
// The rules are made up. They borrow Empire's map characters, its hexes and
// the way its games tend to go, not its arithmetic.

export const STEPS_PER_SECOND = 4
export const LENGTH = 120 * STEPS_PER_SECOND

const seconds = (n) => Math.round(n * STEPS_PER_SECOND)

const SHIPS_FROM = seconds(28)
// Until now a captain sails to random points. From here, one who has found
// nobody is told where a rival lives, so every game gets its invasions.
const RUMORS_FROM = seconds(42)
const WARHEADS_FROM = seconds(95)
// How often every sector's efficiency goes up, all at once.
const UPDATE_EVERY = seconds(6)
const WORKING_EFFICIENCY = 60
const MOST_SHIPS = 5
const LANDINGS_PER_LOAD = 3
const SMALLEST_HOME = 10

// The smallest map with room for four countries.
export const FEWEST_COLUMNS = 18
export const FEWEST_ROWS = 24

const SEA = "."
const WILDERNESS = "-"
const MOUNTAIN = "^"
const SANCTUARY = "s"
const CAPITAL = "c"
const HARBOR = "h"
const HIGHWAY = "+"
const FORTRESS = "f"
const WASTELAND = "\\"

// What a sector can be designated, how likely each is, how many sectors a
// country needs before it bothers, and the most it will have.
const DESIGNATIONS = [
  { glyph: "m", weight: 6, from: 0, most: 6 },
  { glyph: "g", weight: 4, from: 0, most: 3 },
  { glyph: "a", weight: 5, from: 0, most: 5 },
  { glyph: HIGHWAY, weight: 3, from: 4, most: 99 },
  { glyph: "j", weight: 3, from: 6, most: 3 },
  { glyph: "k", weight: 3, from: 6, most: 3 },
  { glyph: "o", weight: 2, from: 8, most: 2 },
  { glyph: "w", weight: 2, from: 10, most: 1 },
  { glyph: "l", weight: 2, from: 10, most: 2 },
  { glyph: "t", weight: 2, from: 12, most: 2 },
  { glyph: "e", weight: 2, from: 12, most: 2 },
  { glyph: "d", weight: 2, from: 14, most: 2 },
  { glyph: "b", weight: 1, from: 14, most: 1 },
  { glyph: "r", weight: 1, from: 16, most: 1 },
  { glyph: "p", weight: 1, from: 16, most: 1 },
  { glyph: FORTRESS, weight: 3, from: 10, most: 4 },
  { glyph: "*", weight: 2, from: 18, most: 2 }
]

// `pace` is how many steps a ship takes to move one hex.
const SHIP_KINDS = {
  transport:  { pace: 2, guns: 1 },
  destroyer:  { pace: 2, guns: 3 },
  submarine:  { pace: 3, guns: 3 },
  battleship: { pace: 3, guns: 5 }
}

const NAMES = [
  "Tamburaya", "Blefuscu", "Lower Morrow", "Syldavia", "Quandria", "Borduria",
  "Okavari", "Erewhon", "Yunshao", "Srivanta", "Zanduru", "Ruritania", "Ngoravi",
  "Tyrrhia", "Freedonia", "Dravonia", "Zembla", "Chandravat", "Sylvania",
  "Kesselgrad", "Jinzhao", "Meghapuri", "Jayantara", "Bellanova", "Halvorsk",
  "San Serriffe", "Haoling", "Luang Sarai", "Graustark", "Grand Fenwick",
  "Port Mirren", "Lilliput", "Velmark", "Ostermoor"
]

// A small random number generator (mulberry32). Math.random can't be seeded.
function randomFrom(seed) {
  let state = seed >>> 0
  return () => {
    state = (state + 0x6d2b79f5) >>> 0
    let t = state
    t = Math.imul(t ^ (t >>> 15), t | 1)
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

export class BackgroundGame {
  // `columns` hexes across and `rows` down. Odd rows sit half a hex to the
  // right. The world wraps at every edge, as Empire's does, which needs an
  // even number of rows.
  constructor({ seed, columns, rows }) {
    this.random = randomFrom(seed)
    this.columns = columns
    this.rows = rows + (rows % 2)
    this.now = 0
    // Sooner if one country beats all the others.
    this.endsAt = LENGTH
    this.over = false
    this.ships = []
    this.nextShipId = 1
    // Everything that has happened: { step, kind, ... }. A finished game holds
    // several hundred.
    this.events = []
    this.clearChanges()

    this.sectors = Array.from({ length: this.columns * this.rows }, () => ({
      glyph: SEA, island: null, owner: null, settler: null, efficiency: 0, designateAt: null,
      quietUntil: 0, flashAgainAt: 0
    }))
    this.neighbors = this.sectors.map((_, at) => this.findNeighbors(at))
    this.makeCountries(this.makeLand())
    if (this.random() < 0.4) this.warheadAt = this.between(WARHEADS_FROM, LENGTH - seconds(8))
  }

  // Moves the game on one step. Returns what a drawing needs to know:
  //   changed  the sectors that look different, as a Set of indexes
  //   flashes  [{ at, kind }], kind being "explored" or "battle"
  //   news     sentences worth showing someone, oldest first
  step() {
    this.clearChanges()
    if (this.over) return this.changes

    this.now += 1
    if (this.now % UPDATE_EVERY === 0) this.update()
    for (const country of this.countries) this.takeTurn(country)
    for (const ship of [...this.ships]) if (this.ships.includes(ship)) this.sail(ship)
    this.fightAtSea()
    this.fireFortresses()
    if (this.now === this.warheadAt) this.dropWarhead()
    if (this.standings().filter(({ country }) => country.broken).length < 2 && this.now > SHIPS_FROM) {
      this.endsAt = Math.min(this.endsAt, this.now + seconds(4))
    }
    if (this.now >= this.endsAt) this.finish()
    return this.changes
  }

  // ── The map ─────────────────────────────────────────────────────────────

  row(at) { return Math.floor(at / this.columns) }
  column(at) { return at % this.columns }

  // Where a hex's center is, in hexes across and down from the first one.
  position(at) {
    const row = this.row(at)
    return { x: this.column(at) + (row % 2) / 2, y: row * Math.sqrt(3) / 2 }
  }

  findNeighbors(at) {
    const row = this.row(at)
    const column = this.column(at)
    const shift = row % 2
    return [[0, -1], [0, 1], [-1, shift - 1], [-1, shift], [1, shift - 1], [1, shift]].map(([down, across]) =>
      ((row + down + this.rows) % this.rows) * this.columns + (column + across + this.columns) % this.columns)
  }

  // Every sector within `reach` hexes, the first included.
  within(at, reach) {
    const found = new Set([at])
    let edge = [at]
    for (let i = 0; i < reach; i++) {
      edge = edge.flatMap((e) => this.neighbors[e]).filter((n) => !found.has(n) && found.add(n))
    }
    return [...found]
  }

  isSea(at) { return this.sectors[at].glyph === SEA }
  isCoast(at) { return !this.isSea(at) && this.neighbors[at].some((n) => this.isSea(n)) }

  // Steps to `goal` from everywhere that can reach it through sectors that
  // pass `open`; everywhere else is Infinity. A ship or a road follows it down.
  distancesTo(goal, open) {
    const distances = new Array(this.sectors.length).fill(Infinity)
    distances[goal] = 0
    const queue = [goal]
    for (let i = 0; i < queue.length; i++) {
      for (const n of this.neighbors[queue[i]]) {
        if (distances[n] !== Infinity || !open(n)) continue
        distances[n] = distances[queue[i]] + 1
        queue.push(n)
      }
    }
    return distances
  }

  // One island near each corner for each country, so that the middle of the
  // page, where the text is, is mostly sea. Then smaller islands nobody
  // starts on. Returns the countries' islands as lists of sectors.
  makeLand() {
    const countries = this.random() < 0.4 ? 3 : 4
    let size = Math.max(SMALLEST_HOME * 1.5, Math.min(46, this.sectors.length * 0.04))
    let homes = this.makeHomes(countries, size)
    // On a small map one island can leave no room for the next.
    while (homes.some((home) => home.length < SMALLEST_HOME)) {
      this.sectors.forEach((sector) => Object.assign(sector, { glyph: SEA, island: null }))
      size = Math.max(SMALLEST_HOME, size * 0.95)
      homes = this.makeHomes(countries, size)
    }

    const islets = Math.round(this.sectors.length / 170)
    for (let i = 0; i < islets; i++) {
      this.growIsland(this.pickIndex(), this.between(2, 6), countries + i, 2)
    }

    this.fillLakes()
    this.sectors.forEach((sector) => {
      if (sector.glyph === WILDERNESS && this.random() < 0.09) sector.glyph = MOUNTAIN
    })
    return homes
  }

  makeHomes(countries, size) {
    const across = this.columns > this.rows ? 0.16 : 0.27
    const corners = this.shuffle([[across, 0.22], [1 - across, 0.22], [across, 0.78], [1 - across, 0.78]])
    return corners.slice(0, countries).map(([x, y], island) => {
      const column = Math.round(this.columns * (x + (this.random() - 0.5) * 0.08))
      const row = Math.round(this.rows * (y + (this.random() - 0.5) * 0.1))
      const sectors = Math.max(SMALLEST_HOME, Math.round(size * (0.85 + this.random() * 0.3)))
      return this.growIsland(row * this.columns + column, sectors, island, 3)
    })
  }

  // Adds land around `start`, a sector at a time, staying `gap` hexes from any
  // other island and off the edges of the map.
  growIsland(start, size, island, gap) {
    const center = this.position(start)
    const stretch = 0.8 + this.random() * 0.7
    // Each sector's own share of luck, kept for as long as the island grows,
    // is what gives it bays and headlands instead of a round coast.
    const luck = this.sectors.map(() => this.random() * 4)
    const land = []
    const edge = new Set([start])
    const fits = (at) => {
      const row = this.row(at)
      const column = this.column(at)
      return this.isSea(at) && row >= 2 && row < this.rows - 3 && column >= 1 && column < this.columns - 2 &&
        this.within(at, gap).every((n) => this.isSea(n) || this.sectors[n].island === island)
    }

    while (land.length < size && edge.size > 0) {
      const next = this.lowest([...edge], (at) => {
        const { x, y } = this.position(at)
        return Math.hypot((x - center.x) / stretch, (y - center.y) * stretch) + luck[at]
      })
      edge.delete(next)
      if (!fits(next)) continue
      Object.assign(this.sectors[next], { glyph: WILDERNESS, island })
      land.push(next)
      this.neighbors[next].forEach((n) => { if (this.isSea(n)) edge.add(n) })
    }
    return land
  }

  // A ship has to be able to sail from any coast to any other, so sea that is
  // cut off from the first corner's becomes land.
  fillLakes() {
    const reached = this.distancesTo(0, (at) => this.isSea(at))
    this.sectors.forEach((sector, at) => {
      if (sector.glyph !== SEA || reached[at] !== Infinity) return
      const shore = this.neighbors[at].find((n) => !this.isSea(n))
      Object.assign(sector, { glyph: WILDERNESS, island: this.sectors[shore]?.island ?? null })
    })
  }

  // ── The countries ───────────────────────────────────────────────────────

  makeCountries(homes) {
    const names = this.shuffle(NAMES)
    // Now and then someone signs up and never plays. Their sanctuary sits
    // there, untouchable, until the end.
    const absent = homes.length === 4 && this.random() < 0.25 ? this.pickIndex(homes) : null

    this.countries = homes.map((home, id) => {
      const middle = this.position(home[0])
      const inland = [...home].sort((a, b) => this.apart(a, middle) - this.apart(b, middle))
      const first = inland[0]
      const second = this.neighbors[first].find((n) => home.includes(n))
      const country = {
        id, home, name: names[id], capital: first, alive: true, absent: id === absent,
        broken: false, breaksAt: this.between(seconds(1.5), seconds(5)),
        // How quickly this player does everything.
        drive: 0.8 + this.random() * 0.5,
        exploring: 0, attackAt: 0, launchAt: SHIPS_FROM + this.between(0, seconds(3)), knows: new Set()
      }
      for (const at of [first, second]) {
        Object.assign(this.sectors[at], { glyph: SANCTUARY, owner: id, settler: id, efficiency: 100 })
      }
      return country
    })
  }

  owned(country) {
    const found = []
    this.sectors.forEach((sector, at) => { if (sector.owner === country.id) found.push(at) })
    return found
  }

  takeTurn(country) {
    if (!country.alive || country.absent) return
    if (!country.broken) {
      if (this.now >= country.breaksAt) this.breakSanctuary(country)
      return
    }
    const owned = this.owned(country)
    this.explore(country, owned)
    this.designate(country, owned)
    this.launch(country, owned)
    this.attack(country, owned)
  }

  breakSanctuary(country) {
    country.broken = true
    for (const at of this.owned(country)) {
      this.sectors[at].glyph = CAPITAL
      this.changes.changed.add(at)
    }
    this.record("break", { country: country.id }, `${country.name} breaks sanctuary.`)
  }

  // Slow at first and faster as there is more edge to explore from. A country
  // has its home island in about 25 seconds.
  explore(country, owned) {
    country.exploring += (country.home.length / seconds(19)) * country.drive * Math.min(1, 0.3 + owned.length / 14)
    while (country.exploring >= 1) {
      country.exploring -= 1
      const edge = [...new Set(owned.flatMap((at) => this.neighbors[at]))].filter((at) => this.isFree(at))
      if (edge.length === 0) return
      this.settle(country, this.pick(edge))
    }
  }

  isFree(at) {
    const { glyph, owner } = this.sectors[at]
    return owner === null && glyph !== SEA && glyph !== WASTELAND
  }

  settle(country, at) {
    const sector = this.sectors[at]
    Object.assign(sector, { owner: country.id, settler: country.id, efficiency: 0 })
    if (sector.glyph !== MOUNTAIN) sector.designateAt = this.now + this.between(3, seconds(4))
    this.flash(at, "explored")
    this.record("explore", { country: country.id, at })
  }

  designate(country, owned) {
    for (const at of owned) {
      const sector = this.sectors[at]
      if (sector.designateAt === null || sector.designateAt > this.now) continue
      sector.designateAt = null
      const glyph = this.chooseDesignation(owned, at)
      if (!glyph) continue
      this.changeDesignation(at, glyph)
      this.record("designate", { country: country.id, at, glyph })
      if (glyph === HARBOR) this.buildRoad(country, owned, at)
    }
  }

  chooseDesignation(owned, at) {
    const count = (glyph) => owned.filter((o) => this.sectors[o].glyph === glyph).length
    if (this.isCoast(at) && count(HARBOR) < 1 + Math.floor(owned.length / 15)) return HARBOR
    // Some land never gets used for anything.
    if (this.random() < 0.08) return null

    const choices = DESIGNATIONS.filter((d) => owned.length >= d.from && count(d.glyph) < d.most)
    let left = this.random() * choices.reduce((sum, d) => sum + d.weight, 0)
    return choices.find((d) => (left -= d.weight) < 0)?.glyph ?? null
  }

  changeDesignation(at, glyph) {
    Object.assign(this.sectors[at], { glyph, efficiency: 0, designateAt: null })
    this.changes.changed.add(at)
  }

  // A highway from the capital to a new harbor, over whatever isn't in use.
  buildRoad(country, owned, harbor) {
    const mine = new Set(owned)
    const distances = this.distancesTo(harbor, (at) => mine.has(at))
    let at = country.capital
    if (distances[at] === Infinity) return
    while (distances[at] > 1) {
      at = this.lowest(this.neighbors[at], (n) => distances[n] + (this.sectors[n].glyph === HIGHWAY ? 0 : 0.5))
      if (this.sectors[at].glyph === WILDERNESS) this.changeDesignation(at, HIGHWAY)
    }
  }

  // Efficiency goes up everywhere at once, and conquered land may rise up.
  update() {
    this.sectors.forEach((sector, at) => {
      if (sector.owner === null) return
      if (sector.efficiency < 100) {
        sector.efficiency = Math.min(100, sector.efficiency + this.between(20, 34))
        this.changes.changed.add(at)
      }
      const settler = this.countries[sector.settler]
      if (settler && settler.id !== sector.owner && settler.alive && this.random() < 0.02) {
        this.flash(at, "battle")
        this.record("revolt", { country: settler.id, at }, `Guerrillas take a sector back for ${settler.name}.`)
        this.capture(settler, at)
      }
    })
  }

  // ── War on land ─────────────────────────────────────────────────────────

  // A country with an enemy next door attacks across the border every second
  // or two. The bigger one usually wins, and a fortress is hard to take.
  attack(country, owned) {
    if (this.now < country.attackAt) return
    const fronts = owned.flatMap((from) => this.neighbors[from]
      .filter((at) => this.isEnemyLand(country, at) && this.sectors[at].quietUntil <= this.now)
      .map((at) => ({ from, at })))
    if (fronts.length === 0) return

    country.attackAt = this.now + this.between(3, 7)
    const { from, at } = this.pick(fronts)
    this.assault(country, from, at)
  }

  isEnemyLand(country, at) {
    const { owner, glyph } = this.sectors[at]
    return owner !== null && owner !== country.id && glyph !== SANCTUARY
  }

  assault(country, from, at) {
    const defender = this.countries[this.sectors[at].owner]
    const cover = { [FORTRESS]: 2.2, [CAPITAL]: 1.7 }[this.sectors[at].glyph] ?? 1.1
    const strength = (c) => c.drive * (12 + this.owned(c).length)
    const won = this.random() * strength(country) > this.random() * strength(defender) * cover

    this.flash(from, "battle")
    this.flash(at, "battle")
    this.sectors[at].quietUntil = this.now + seconds(1)
    this.record("battle", { country: country.id, against: defender.id, at, won })
    if (won) this.capture(country, at)
    return won
  }

  capture(country, at) {
    const sector = this.sectors[at]
    const loser = this.countries[sector.owner]
    sector.owner = country.id
    sector.efficiency = Math.round(sector.efficiency / 2)
    this.changes.changed.add(at)
    if (loser) this.afterLoss(loser, at, country)
  }

  // A country that loses its capital names another; one with nothing left is
  // out, and its ships with it.
  afterLoss(loser, at, winner = null) {
    const left = this.owned(loser)
    if (left.length === 0) {
      loser.alive = false
      this.ships.filter((ship) => ship.country === loser.id).forEach((ship) => this.sink(ship))
      this.record("eliminated", { country: loser.id }, `${loser.name} is no more.`)
    } else if (loser.capital === at) {
      loser.capital = left.find((l) => this.sectors[l].glyph === CAPITAL) ?? this.pick(left)
      if (this.sectors[loser.capital].glyph !== CAPITAL) this.changeDesignation(loser.capital, CAPITAL)
      if (winner) this.record("capital taken", { country: winner.id, at }, `${winner.name} takes the capital of ${loser.name}!`)
    }
  }

  // ── Ships ───────────────────────────────────────────────────────────────

  launch(country, owned) {
    if (this.now < country.launchAt) return
    const fleet = this.ships.filter((ship) => ship.country === country.id)
    if (fleet.length >= MOST_SHIPS) return
    const berths = owned
      .filter((at) => this.sectors[at].glyph === HARBOR && this.sectors[at].efficiency >= WORKING_EFFICIENCY)
      .flatMap((at) => this.neighbors[at])
      .filter((at) => this.isSea(at) && !this.shipAt(at))
    if (berths.length === 0) return

    // Something that can land troops first, then whatever takes their fancy.
    const kind = fleet.some((ship) => ship.kind === "transport")
      ? this.pick(["transport", "destroyer", "destroyer", "submarine", "battleship"])
      : "transport"
    const ship = {
      id: this.nextShipId++, country: country.id, kind, at: this.pick(berths),
      landings: LANDINGS_PER_LOAD, course: null, readyAt: 0
    }
    this.ships.push(ship)
    this.changes.changed.add(ship.at)
    country.launchAt = this.now + this.between(seconds(3), seconds(8))
    this.record("launch", { country: country.id, ship: kind }, `${country.name} launches a ${kind}.`)
  }

  shipAt(at) { return this.ships.find((ship) => ship.at === at) }

  sink(ship) {
    this.ships = this.ships.filter((other) => other !== ship)
    this.changes.changed.add(ship.at)
  }

  sail(ship) {
    if (this.now < ship.readyAt || (this.now + ship.id) % SHIP_KINDS[ship.kind].pace !== 0) return
    const country = this.countries[ship.country]
    if (ship.kind === "transport" && this.landTroops(country, ship)) return

    if (!ship.course || ship.course[ship.at] === 0 || this.random() < 0.01) {
      // Back at the harbor with nobody aboard: load up again.
      if (ship.landings === 0 && ship.course?.[ship.at] === 0) ship.landings = LANDINGS_PER_LOAD
      ship.course = this.plotCourse(country, ship)
    }
    const open = this.neighbors[ship.at].filter((at) => this.isSea(at) && !this.shipAt(at))
    if (open.length === 0) return
    const next = this.lowest(open, (at) => ship.course[at] + this.random() * 0.9)
    this.changes.changed.add(ship.at)
    this.changes.changed.add(next)
    ship.at = next
    this.lookAround(country, ship)
  }

  // Where to go next: home if the troops are all ashore; to an empty island or
  // a rival it knows of if it carries troops; and otherwise anywhere at all.
  plotCourse(country, ship) {
    let goal = null
    if (ship.landings === 0) {
      goal = this.berthNear(this.owned(country).filter((at) => this.sectors[at].glyph === HARBOR))
    } else if (ship.kind === "transport" && this.random() < 0.3) {
      goal = this.berthNear(this.freeIslands(country))
    } else if (ship.kind === "transport" || this.random() < 0.4) {
      const rivals = this.countries.filter((c) => c.id !== country.id && c.alive && c.broken)
      const known = rivals.filter((c) => country.knows.has(c.id))
      const target = this.pick(known.length > 0 ? known : (this.now >= RUMORS_FROM ? rivals : []))
      if (target) goal = this.berthNear(this.owned(target))
    }
    if (goal === null) {
      do { goal = this.pickIndex() } while (!this.isSea(goal))
    }
    return this.distancesTo(goal, (at) => this.isSea(at))
  }

  freeIslands(country) {
    return [...this.sectors.keys()].filter((at) => this.isFree(at) && !country.home.includes(at))
  }

  berthNear(sectors) {
    return this.pick(sectors.flatMap((at) => this.neighbors[at]).filter((at) => this.isSea(at)))
  }

  lookAround(country, ship) {
    for (const at of this.within(ship.at, 3)) {
      const other = this.countries[this.sectors[at].owner]
      if (!other || other === country || country.knows.has(other.id)) continue
      country.knows.add(other.id)
      this.record("sighting", { country: country.id, of: other.id }, `${country.name} sights the coast of ${other.name}.`)
      // Whatever it was looking for, it has found something better.
      ship.course = null
      return
    }
  }

  // Puts troops ashore on a rival's coast, or on an island nobody has.
  landTroops(country, ship) {
    if (ship.landings === 0) return false
    const shore = this.neighbors[ship.at]
    const free = shore.filter((at) => this.isFree(at) && !country.home.includes(at))
    const enemy = shore.filter((at) => this.isEnemyLand(country, at))
    if (free.length === 0 && enemy.length === 0) return false

    ship.landings -= 1
    ship.readyAt = this.now + seconds(1.5)
    ship.course = ship.landings === 0 ? null : ship.course
    if (free.length > 0) {
      this.settle(country, this.pick(free))
      return true
    }
    const at = this.pick(enemy)
    const defender = this.countries[this.sectors[at].owner]
    const won = this.assault(country, ship.at, at)
    this.record("landing", { country: country.id, against: defender.id, at, won },
      won ? `${country.name} lands troops on ${defender.name}.` : `${defender.name} drives ${country.name} back into the sea.`)
    return true
  }

  fightAtSea() {
    for (const ship of [...this.ships]) {
      if (this.now < (ship.gunsAt ?? 0) || !this.ships.includes(ship)) continue
      const enemy = this.neighbors[ship.at].map((at) => this.shipAt(at))
        .find((other) => other && other.country !== ship.country && this.now >= (other.gunsAt ?? 0))
      if (!enemy) continue

      ship.gunsAt = enemy.gunsAt = this.now + seconds(1.5)
      this.flash(ship.at, "battle")
      this.flash(enemy.at, "battle")
      this.record("sea battle", { country: ship.country, against: enemy.country })
      if (this.random() < 0.4) continue

      const guns = (s) => SHIP_KINDS[s.kind].guns * this.random()
      const [winner, loser] = guns(ship) >= guns(enemy) ? [ship, enemy] : [enemy, ship]
      this.sinkFor(loser, `${this.countries[winner.country].name}'s ${winner.kind}`)
    }
  }

  fireFortresses() {
    this.sectors.forEach((sector, at) => {
      if (sector.glyph !== FORTRESS || sector.owner === null || sector.efficiency < WORKING_EFFICIENCY) return
      if (sector.quietUntil > this.now) return
      const target = this.ships.find((ship) => ship.country !== sector.owner && this.within(at, 2).includes(ship.at))
      if (!target) return

      sector.quietUntil = this.now + seconds(2.5)
      this.flash(at, "battle")
      this.flash(target.at, "battle")
      this.record("shelling", { country: sector.owner, against: target.country, at })
      if (this.random() < 0.3) this.sinkFor(target, `A fortress in ${this.countries[sector.owner].name}`)
    })
  }

  sinkFor(ship, by) {
    this.sink(ship)
    this.record("sinking", { country: ship.country, ship: ship.kind }, `${by} sinks a ${ship.kind} from ${this.countries[ship.country].name}.`)
  }

  // ── The end ─────────────────────────────────────────────────────────────

  // The largest country drops one warhead on its largest rival. What it hits
  // is wasteland for the rest of the game.
  dropWarhead() {
    const [first, second] = this.standings().filter(({ country }) => country.broken)
    if (!second) return
    const target = this.pick(this.owned(second.country))
    this.record("warhead", { country: first.country.id, against: second.country.id, at: target },
      `${first.country.name} drops a nuclear warhead on ${second.country.name}.`)
    for (const at of this.within(target, 1)) {
      this.flash(at, "battle")
      const ship = this.shipAt(at)
      if (ship) this.sink(ship)
      const sector = this.sectors[at]
      if (sector.glyph === SEA || sector.glyph === SANCTUARY) continue
      const loser = this.countries[sector.owner]
      Object.assign(sector, { glyph: WASTELAND, owner: null, settler: null, efficiency: 0, designateAt: null })
      if (loser) this.afterLoss(loser, at)
    }
  }

  standings() {
    return this.countries.filter((country) => country.alive)
      .map((country) => ({ country, sectors: this.owned(country).length }))
      .sort((a, b) => b.sectors - a.sectors)
  }

  finish() {
    this.over = true
    const [first] = this.standings()
    this.record("over", { country: first.country.id },
      `The game is over. ${first.country.name} holds the most land, with ${first.sectors} sectors.`)
  }

  // ── Bookkeeping ─────────────────────────────────────────────────────────

  clearChanges() { this.changes = { changed: new Set(), flashes: [], news: [] } }

  // One hex flashes red at most once a second, however much goes on there,
  // because fast red flicker can bring on a seizure.
  flash(at, kind) {
    const sector = this.sectors[at]
    this.changes.changed.add(at)
    if (kind === "battle") {
      if (this.now < sector.flashAgainAt) return
      sector.flashAgainAt = this.now + seconds(1)
    }
    this.changes.flashes.push({ at, kind })
  }

  record(kind, details, news = null) {
    this.events.push({ step: this.now, kind, ...details })
    if (news) this.changes.news.push(news)
  }

  // A whole number from `low` up to and including `high`.
  between(low, high) { return low + Math.floor(this.random() * (high - low + 1)) }
  pickIndex(list = this.sectors) { return Math.floor(this.random() * list.length) }
  pick(list) { return list.length > 0 ? list[this.pickIndex(list)] : null }

  shuffle(list) {
    const shuffled = [...list]
    for (let i = shuffled.length - 1; i > 0; i--) {
      const j = this.between(0, i)
      ;[shuffled[i], shuffled[j]] = [shuffled[j], shuffled[i]]
    }
    return shuffled
  }

  // The item with the lowest score, asking for each score once.
  lowest(list, score) {
    let best = null
    let bestScore = Infinity
    for (const item of list) {
      const itemScore = score(item)
      if (best === null || itemScore < bestScore) { best = item; bestScore = itemScore }
    }
    return best
  }

  apart(at, { x, y }) {
    const here = this.position(at)
    return Math.hypot(here.x - x, here.y - y)
  }
}
