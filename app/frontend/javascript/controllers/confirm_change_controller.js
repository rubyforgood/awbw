import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="confirm-change"
//
// Asks for confirmation on submit when any field target differs from the value it loaded with.
export default class extends Controller {
  static targets = ["field"];
  static values = { message: String };

  guard(event) {
    if (!this.fieldTargets.some((field) => field.value.trim() !== field.defaultValue.trim())) return;
    if (window.confirm(this.messageValue)) return;

    event.preventDefault();
    event.stopImmediatePropagation();
  }
}
