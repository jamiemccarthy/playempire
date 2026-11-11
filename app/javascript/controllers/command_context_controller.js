import { Controller } from "@hotwired/stimulus"
import { pageCommandContext } from "command_line_help"

// The context line above the command field (empire/outputs/_prompt.html.erb):
// the commands the typed word could become, the form of the one it names, or
// the values the current argument takes, worked out in the browser on every
// change (commandContext in command_line_help.js). The prompt it sits in is
// replaced each time Empire prompts, so on connect it fills itself from the
// field as it stands.
export default class extends Controller {
  connect() {
    this.onInput = (event) => this.show(event.detail.text)
    document.addEventListener("command:input", this.onInput)
    this.show(document.getElementById("command_line")?.value ?? "")
  }

  disconnect() {
    document.removeEventListener("command:input", this.onInput)
  }

  show(text) {
    this.element.textContent = pageCommandContext(text)
  }
}
