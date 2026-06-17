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
    const frame = this.element.closest("turbo-frame") || this.element
    if (frame && frame.reload) {
      frame.reload()
    } else if (this.hasUrlValue) {
      frame.setAttribute("src", this.urlValue)
    }
  }
}
