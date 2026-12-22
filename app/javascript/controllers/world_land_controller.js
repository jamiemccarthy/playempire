import { Controller } from "@hotwired/stimulus"

// Below this many sectors a country can't have one of each kind of sector a
// full economy uses: about twenty, from the capital, mines and factories to
// the harbor, airfield and headquarters.
const CRAMPED_BELOW = 20
const SMALL_BELOW = 30
const LARGE_FROM = 80

// Sea sectors between one country's home island and the nearest other.
// Rounded, two can be bridged: a bridge span needs land beside it, on either
// shore. A fortress fires about 3 sectors when a game starts and 5 at
// technology 150.
const BRIDGEABLE_UP_TO = 2.5
const FORT_RANGE = 5
const WIDE_OCEAN_FROM = 12

// The new-game form's world size, countries and sectors per country. Under
// the sectors field it says what the four choices mean for the game: how much
// of the world is land, whether each country's land is cramped or large, and
// how much sea lies between countries. It is rewritten on every change.
//
// It also says when that much land won't fit the world, using the same
// calculation and constants as WorldLand (app/lib/world_land.rb). With
// enforce set (the player's form), that marks the field invalid, as does a
// world with one side more than maxSideRatio times the other, so the browser
// won't submit the form. PlayerGameCreation refuses the same choices.
export default class extends Controller {
  static targets = ["width", "height", "countries", "sectors", "advice"]
  static values = {
    spacing: Number,
    shore: Number,
    tallLoss: Number,
    maxSideRatio: Number,
    enforce: Boolean
  }

  connect() {
    this.refresh()
  }

  refresh() {
    const [width, height, countries, sectors] =
      [this.widthTarget, this.heightTarget, this.countriesTarget, this.sectorsTarget].map((input) => input.valueAsNumber)

    const lopsided = Math.max(width, height) > this.maxSideRatioValue * Math.min(width, height)
    this.enforceOn(this.heightTarget, lopsided && `Neither side can be more than ${this.maxSideRatioValue} times the other.`)

    if (![width, height, countries, sectors].every((n) => n >= 1)) {
      this.enforceOn(this.sectorsTarget, "")
      this.show("")
      return
    }

    const largest = this.largestPerCountry(width, height, countries)
    if (sectors > largest) {
      const problem = this.tooMuchLand(largest)
      this.enforceOn(this.sectorsTarget, problem)
      this.show(problem, "bad")
      return
    }

    this.enforceOn(this.sectorsTarget, "")
    this.show([
      landShare(width, height, countries, sectors),
      sizeAdvice(sectors),
      countries > 1 && seaAdvice(seaBetween(width, height, countries, sectors))
    ].filter(Boolean).join(" "))
  }

  tooMuchLand(largest) {
    const least = Number(this.sectorsTarget.min)
    if (largest < least) {
      return "This world is too small for that many countries. Make it bigger or choose fewer countries."
    }
    return `Too much land for this world: it has room for at most ${largest} sectors per country. ` +
      "Choose fewer sectors or countries, or make the world bigger."
  }

  largestPerCountry(width, height, countries) {
    const shape = height > width ? 1 - this.tallLossValue * (height / width - 1) : 1
    const root = this.spacingValue * shape * Math.sqrt(width * height / 2 / countries) - this.shoreValue
    return root > 0 ? Math.floor(root ** 2) : 0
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

function sizeAdvice(sectors) {
  if (sectors < CRAMPED_BELOW) {
    return "Cramped: a country hasn't room for one of each kind of sector, so a full economy means taking land overseas."
  }
  if (sectors < SMALL_BELOW) return "Small countries: room for one of each kind of sector and little more."
  if (sectors < LARGE_FROM) return "Room for a full economy."
  return "Large countries: a lot of sectors for each player to explore, designate and supply."
}

// About how many sea sectors lie between neighboring home islands, fitted to
// worlds fairland built: usually within one of the average under 10, and
// within three beyond that (2026-12-21). fairland never leaves fewer than two.
function seaBetween(width, height, countries, sectors) {
  return Math.max(2, 0.92 * Math.sqrt(width * height / 2 / countries) - 1.22 * Math.sqrt(sectors) - 0.34)
}

function seaAdvice(sea) {
  const about = `about ${Math.round(sea)} sectors of sea between neighbors`
  if (sea <= BRIDGEABLE_UP_TO) {
    return `Hardly any sea: ${about}, close enough to bridge, so expect wars over land with little for a navy to do.`
  }
  if (sea <= FORT_RANGE) return `Narrow seas: ${about}, which fortresses can come to fire across.`
  if (sea < WIDE_OCEAN_FROM) return `Open seas: ${about}, so reaching a rival takes ships.`
  return `Wide oceans: ${about}, so countries may be slow to find each other.`
}
