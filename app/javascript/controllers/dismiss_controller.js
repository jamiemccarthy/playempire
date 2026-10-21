import { Controller } from "@hotwired/stimulus"

// Removes the element it is on. For notices that stay gone until the server
// next renders them.
export default class extends Controller {
  dismiss() {
    this.element.remove()
  }
}
