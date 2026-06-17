import { Controller } from "@hotwired/stimulus"

// Periodically reloads the enclosing Turbo Frame so the dashboard stays live.
// Pauses while the tab is hidden to avoid hammering the host.
export default class extends Controller {
  static values = { interval: { type: Number, default: 5000 }, url: String }

  connect() {
    this.timer = setInterval(() => this.reload(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  reload() {
    if (document.hidden) return
    // Don't reload while a type-to-confirm popover is open — reloading the frame
    // would close the <details> and discard what the user is typing.
    if (this.element.querySelector("details[open]")) return

    const frame = this.element.closest("turbo-frame") || this.element
    if (frame.getAttribute("src")) {
      // A frame with a src re-fetches it on reload().
      frame.reload()
    } else if (this.hasUrlValue) {
      // reload() is a no-op on a src-less (eager) frame, so set src to start
      // fetching; from here on it has a src and takes the reload() path above.
      frame.src = this.urlValue
    }
  }
}
