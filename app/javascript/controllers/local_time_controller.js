import { Controller } from "@hotwired/stimulus"

// Replaces a <time datetime="..."> element's UTC text with the same instant
// in the viewer's own time zone, naming the zone.
export default class extends Controller {
  connect() {
    const date = new Date(this.element.getAttribute("datetime"))
    if (isNaN(date)) return

    this.element.textContent = date.toLocaleString(undefined, {
      dateStyle: "medium", timeStyle: "short", timeZoneName: "short"
    })
  }
}
