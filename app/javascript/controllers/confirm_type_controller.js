import { Controller } from "@hotwired/stimulus"

// Type-to-confirm gate for destructive actions. The submit button stays
// disabled until the typed value exactly matches `match` (a container
// short_name or a route host/service). No node/Tailwind — vanilla DOM.
//
//   <form data-controller="confirm-type" data-confirm-type-match-value="blog-web-abc">
//     <input data-confirm-type-target="input" data-action="input->confirm-type#check">
//     <button data-confirm-type-target="submit" disabled>Remove</button>
//   </form>
export default class extends Controller {
  static targets = ["input", "submit"]
  static values = { match: String }

  connect() {
    this.check()
    this.inputTarget.focus()
  }

  check() {
    const ok = this.inputTarget.value === this.matchValue
    this.submitTarget.disabled = !ok
    this.submitTarget.setAttribute("aria-disabled", String(!ok))
  }
}
