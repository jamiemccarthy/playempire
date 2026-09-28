import { Controller } from "@hotwired/stimulus"

// Submits the replay timeline's scrub form when the range slider is released.
// A range input fires `change` once per drag, on release — not once per frame
// of movement — so navigating on `change` keeps scrubbing to one request per
// settled position, which is what "does not refetch the world per frame" needs.
export default class extends Controller {
  connect() {
    this.form = this.element.querySelector("form")
  }

  scrub() {
    this.form?.requestSubmit()
  }
}