import { Controller } from "@hotwired/stimulus"

// How roomy a home island is, by its sectors that aren't mountains. Below the
// first it can't have one of each kind of sector a full economy uses: about
// twenty, from the capital, mines and factories to the harbor, airfield and
// headquarters.
const CRAMPED_BELOW = 20
const SMALL_BELOW = 26
const LARGE_FROM = 70

// Sea sectors between one country's home island and the nearest other.
// Rounded, two can be bridged: a bridge span needs land beside it, on either
// shore. Firing across n sectors of sea takes a range of n + 1, and a
// fortress's is about 3 when a game starts, 5 at technology 150 and 6 at 325.
const BRIDGEABLE_UP_TO = 2.5
const FORT_RANGE = 5
const WIDE_OCEAN_FROM = 12

// The sea between neighbors in a recommended world: too wide to bridge and out
// of fortress range, without making rivals hard to find.
const RECOMMENDED_SEA = 6

// How many sea sectors lie between neighboring home islands: SEA_SPACING *
// sqrt(world sectors per country) - reach * sqrt(home island + SEA_ISLANDS) -
// SEA_SHORE, where reach is SEA_LAND, and SEA_JAGGED more for a coast that is
// all jagged than for one as jagged as usual. Fitted to worlds fairland built:
// usually within one of the average under 10, and within three beyond that
// (2026-12-21, and 2026-12-24 for coasts from 0 to 50% jagged).
const SEA_SPACING = 0.92
const SEA_LAND = 1.22
const SEA_SHORE = 0.34
const SEA_ISLANDS = 4
const SEA_JAGGED = 0.4
const USUAL_COAST = 10
// fairland never leaves fewer.
const LEAST_SEA = 2

const FIELDS = ["width", "height", "countries", "sectors", "mountains", "coast", "islands", "islandSize"]

// The new-game form's countries, world size and land: sectors per country,
// mountains, jagged coasts, and the small islands. Each has a slider beside
// its number box; the number box is what the form submits, and
// each follows the other.
//
// Changing the number of countries sets the world to the size recommended for
// that many, with the land chosen. Width and height can then be changed freely,
// until the number of countries changes again. Changing the land leaves the
// world's size alone.
//
// A box below says what the choices mean for the game: how much of the world
// is land, each country's home island, mountains and small islands, whether
// that is cramped or large, how much sea lies between countries, and the recommended size when it isn't the one
// chosen. It is rewritten on every change.
//
// It also says when that much land won't fit the world, using the same
// calculation and constants as WorldLand (app/lib/world_land.rb). With
// enforce set (the player's form), that marks the field invalid, as does a
// world with one side more than maxSideRatio times the other, so the browser
// won't submit the form. PlayerGameCreation refuses the same choices.
export default class extends Controller {
  static targets = ["advice", ...FIELDS, ...FIELDS.map((field) => `${field}Slider`)]
  static values = {
    spacing: Number,
    shore: Number,
    tallLoss: Number,
    islandRoom: Number,
    leastHome: Number,
    maxSideRatio: Number,
    enforce: Boolean
  }

  connect() {
    this.refresh()
  }

  // A slider moved: its number box, named by the action's field param, follows.
  slide({ target, params: { field } }) {
    this[`${field}Target`].value = target.value
    if (field === "countries") {
      this.recommend()
    } else {
      this.refresh()
    }
  }

  recommend() {
    const size = this.recommendedSize()
    if (size) {
      this.widthTarget.value = size.width
      this.heightTarget.value = size.height
    }
    this.refresh()
  }

  // The world that leaves RECOMMENDED_SEA between neighbors, twice as wide as
  // it is high, which is about square since columns are numbered by twos. Once
  // the width reaches its slider's end, only the height grows. Null when the
  // countries or the land aren't filled in.
  recommendedSize() {
    const land = this.land()
    if (!filledIn(land)) return null

    const least = Number(this.widthSliderTarget.min)
    const most = Number(this.widthSliderTarget.max)
    const fit = (size) => Math.min(most, Math.max(least, 2 * Math.ceil(size / 2)))
    const perCountry = ((RECOMMENDED_SEA + SEA_SHORE + landReach(land)) / SEA_SPACING) ** 2
    const area = 2 * land.countries * perCountry
    const height = fit(Math.sqrt(area / 2))
    return 2 * height <= most ? { width: 2 * height, height } : { width: most, height: fit(area / most) }
  }

  // What the number boxes hold, by field, and the size of the home island.
  land() {
    const land = Object.fromEntries(FIELDS.map((field) => [field, this[`${field}Target`].valueAsNumber]))
    return { ...land, home: land.sectors - land.islands * land.islandSize }
  }

  refresh() {
    const land = this.land()
    const { width, height, countries, sectors } = land
    FIELDS.forEach((field) => { this[`${field}SliderTarget`].value = land[field] })

    const lopsided = this.enforceValue && Math.max(width, height) > this.maxSideRatioValue * Math.min(width, height) &&
      `Neither side of the world can be more than ${this.maxSideRatioValue} times the other.`
    this.enforceOn(this.heightTarget, lopsided)

    if (!filledIn(land) || !(width >= 1 && height >= 1)) {
      this.sectorsTarget.setCustomValidity("")
      this.show("")
      return
    }

    // GameOptions refuses this on the admin's form too.
    if (land.home < this.leastHomeValue) {
      const problem = this.tooLittleLand(land)
      this.sectorsTarget.setCustomValidity(problem)
      this.show(problem, "bad")
      return
    }
    this.sectorsTarget.setCustomValidity("")

    const largest = this.largestPerCountry(land)
    if (sectors > largest) {
      const problem = this.tooMuchLand(largest)
      this.enforceOn(this.sectorsTarget, problem)
      this.show(problem, "bad")
      return
    }

    if (lopsided) {
      this.show(lopsided, "bad")
      return
    }

    const recommended = this.recommendedSize()
    const asRecommended = recommended.width === width && recommended.height === height
    this.show([
      landShare(width, height, countries, sectors),
      homeIsland(land),
      sizeAdvice(land.home - mountains(land)),
      countries > 1 && seaAdvice(seaBetween(land)),
      !asRecommended && `Recommended size for these countries: ${recommended.width}×${recommended.height}.`
    ].filter(Boolean).join(" "))
  }

  tooLittleLand({ islands, islandSize }) {
    const taken = islands * islandSize
    return `Too little land: the small islands take ${taken} of each country's sectors, and a home island needs at least ` +
      `${this.leastHomeValue}. Choose at least ${taken + this.leastHomeValue} sectors per country, or fewer or smaller islands.`
  }

  tooMuchLand(largest) {
    const { islands, islandSize } = this.land()
    const least = Math.max(Number(this.sectorsTarget.min), islands * islandSize + this.leastHomeValue)
    if (largest < least) {
      return "This world is too small for that many countries and islands. Make it bigger or choose fewer."
    }
    return `Too much land for this world: it has room for at most ${largest} sectors per country. ` +
      "Choose fewer sectors or countries, or make the world bigger."
  }

  largestPerCountry({ width, height, countries, islands, islandSize }) {
    const shape = height > width ? 1 - this.tallLossValue * (height / width - 1) : 1
    const root = this.spacingValue * shape * Math.sqrt(width * height / 2 / countries) - this.shoreValue
    if (root <= 0) return 0
    return Math.max(0, Math.floor(root ** 2) - islands * Math.max(0, this.islandRoomValue - islandSize))
  }

  enforceOn(input, problem) {
    if (this.enforceValue) input.setCustomValidity(problem || "")
  }

  show(text, state) {
    this.adviceTarget.textContent = text
    if (state) {
      this.adviceTarget.dataset.state = state
    } else {
      delete this.adviceTarget.dataset.state
    }
  }
}

function landShare(width, height, countries, sectors) {
  return `Land covers about ${Math.round(100 * countries * sectors / (width * height / 2))}% of the world.`
}

// Whether the numbers a world's land is worked out from are all there.
function filledIn({ countries, sectors, mountains, coast, islands, islandSize }) {
  return [countries, sectors, islandSize].every((n) => n >= 1) && [mountains, coast, islands].every((n) => n >= 0)
}

// How many mountains each home island gets: fairland rounds down.
function mountains({ home, mountains }) {
  return Math.floor(home * mountains / 100)
}

function homeIsland(land) {
  const some = (count, thing) => `${count || "no"} ${thing}${count === 1 ? "" : "s"}`
  const small = land.islands > 0 && ` Each also has ${some(land.islands, "small island")} of about ${some(land.islandSize, "sector")} nearby.`
  return `Each country's home island has ${some(land.home, "sector")}, with ${some(mountains(land), "mountain")}.${small || ""}`
}

function sizeAdvice(usable) {
  if (usable < CRAMPED_BELOW) {
    return "Cramped: a home island hasn't room for one of each kind of sector, so a full economy means taking land overseas."
  }
  if (usable < SMALL_BELOW) return "Small countries: room for one of each kind of sector and little more."
  if (usable < LARGE_FROM) return "Room for a full economy."
  return "Large countries: a lot of sectors for each player to explore, designate and supply."
}

// How much of the way to its neighbor a home island takes up.
function landReach({ home, coast }) {
  return (SEA_LAND + SEA_JAGGED * (coast - USUAL_COAST) / 100) * Math.sqrt(Math.max(0, home) + SEA_ISLANDS)
}

function seaBetween(land) {
  const sea = SEA_SPACING * Math.sqrt(land.width * land.height / 2 / land.countries) - landReach(land) - SEA_SHORE
  return Math.max(LEAST_SEA, sea)
}

function seaAdvice(sea) {
  const about = `about ${Math.round(sea)} sectors of sea between neighbors`
  if (sea <= BRIDGEABLE_UP_TO) {
    return `Hardly any sea: ${about}, close enough to bridge and within fortress range from the start, so expect wars over land with little for a navy to do.`
  }
  if (sea <= FORT_RANGE) return `Narrow seas: ${about}, too wide to bridge, but fortresses can fire across once their owner has the technology.`
  if (sea < WIDE_OCEAN_FROM) return `Open seas: ${about}, too wide to bridge and out of fortress range, so reaching a rival takes ships.`
  return `Wide oceans: ${about}, so countries may be slow to find each other.`
}
