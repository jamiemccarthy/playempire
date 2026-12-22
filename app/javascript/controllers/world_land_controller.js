import { Controller } from "@hotwired/stimulus"

// Below this many sectors a country can't have one of each kind of sector a
// full economy uses: about twenty, from the capital, mines and factories to
// the harbor, airfield and headquarters.
const CRAMPED_BELOW = 20
const SMALL_BELOW = 30
const LARGE_FROM = 80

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
// sqrt(world sectors per country) - SEA_LAND * sqrt(land per country) -
// SEA_SHORE. Fitted to worlds fairland built: usually within one of the
// average under 10, and within three beyond that (2026-12-21).
const SEA_SPACING = 0.92
const SEA_LAND = 1.22
const SEA_SHORE = 0.34
// fairland never leaves fewer.
const LEAST_SEA = 2

// The new-game form's countries, world size and sectors per country. Each has
// a slider beside its number box; the number box is what the form submits, and
// each follows the other.
//
// Changing the number of countries sets the world to the size recommended for
// that many, at the sectors per country chosen. Width and height can then be
// changed freely, until the number of countries changes again. Changing the
// sectors leaves the world alone.
//
// A box below says what the four choices mean for the game: how much of the
// world is land, whether each country's land is cramped or large, how much
// sea lies between countries, and the recommended size when it isn't the one
// chosen. It is rewritten on every change.
//
// It also says when that much land won't fit the world, using the same
// calculation and constants as WorldLand (app/lib/world_land.rb). With
// enforce set (the player's form), that marks the field invalid, as does a
// world with one side more than maxSideRatio times the other, so the browser
// won't submit the form. PlayerGameCreation refuses the same choices.
export default class extends Controller {
  static targets = ["width", "height", "countries", "sectors", "advice",
    "widthSlider", "heightSlider", "countriesSlider", "sectorsSlider"]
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
  // countries or sectors aren't filled in.
  recommendedSize() {
    const countries = this.countriesTarget.valueAsNumber
    const sectors = this.sectorsTarget.valueAsNumber
    if (!(countries >= 1 && sectors >= 1)) return null

    const least = Number(this.widthSliderTarget.min)
    const most = Number(this.widthSliderTarget.max)
    const fit = (size) => Math.min(most, Math.max(least, 2 * Math.ceil(size / 2)))
    const perCountry = ((RECOMMENDED_SEA + SEA_SHORE + SEA_LAND * Math.sqrt(sectors)) / SEA_SPACING) ** 2
    const area = 2 * countries * perCountry
    const height = fit(Math.sqrt(area / 2))
    return 2 * height <= most ? { width: 2 * height, height } : { width: most, height: fit(area / most) }
  }

  refresh() {
    const [width, height, countries, sectors] =
      [this.widthTarget, this.heightTarget, this.countriesTarget, this.sectorsTarget].map((input) => input.valueAsNumber)
    this.widthSliderTarget.value = width
    this.heightSliderTarget.value = height
    this.countriesSliderTarget.value = countries
    this.sectorsSliderTarget.value = sectors

    const lopsided = this.enforceValue && Math.max(width, height) > this.maxSideRatioValue * Math.min(width, height) &&
      `Neither side of the world can be more than ${this.maxSideRatioValue} times the other.`
    this.enforceOn(this.heightTarget, lopsided)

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
    if (lopsided) {
      this.show(lopsided, "bad")
      return
    }

    const recommended = this.recommendedSize()
    const asRecommended = recommended.width === width && recommended.height === height
    this.show([
      landShare(width, height, countries, sectors),
      sizeAdvice(sectors),
      countries > 1 && seaAdvice(seaBetween(width, height, countries, sectors)),
      !asRecommended && `Recommended size for these countries: ${recommended.width}×${recommended.height}.`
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

function seaBetween(width, height, countries, sectors) {
  const sea = SEA_SPACING * Math.sqrt(width * height / 2 / countries) - SEA_LAND * Math.sqrt(sectors) - SEA_SHORE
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
