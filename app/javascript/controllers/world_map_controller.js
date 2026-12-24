import MapController from "controllers/map_controller"

// Hover text for a map of the whole world (world_maps/_map): what the sector
// is, who owns it and how built up it is. It reads the sector as it is drawn at
// that moment, so it stays right while world_movie_controller.js plays.
export default class extends MapController {
  // Country number → { name, color }, and map character → sector type's name.
  static values = { countries: Object, types: Object }

  cellSelector = ".pe-world__sector"

  textFor(sector) {
    const { x, y, glyph, owner, effic } = sector.dataset
    const type = this.typesValue[glyph] || "unknown"
    const lines = [`(${x}, ${y})  ${type}`]
    if (owner !== "0") {
      lines.push(`owned by ${this.countriesValue[owner]?.name || `country ${owner}`}`, `${effic}% efficient`)
    } else if (type !== "sea") {
      lines.push("unclaimed")
    }
    return lines.join("\n")
  }
}
