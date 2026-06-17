import { Controller } from "@hotwired/stimulus"

// Polls the last N log lines and replaces the log body via a Turbo Stream.
export default class extends Controller {
  static values = { url: String, interval: { type: Number, default: 5000 } }

  connect() {
    this.timer = setInterval(() => this.poll(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  async poll() {
    if (document.hidden || !this.hasUrlValue) return
    try {
      const response = await fetch(this.urlValue, {
        headers: { Accept: "text/vnd.turbo-stream.html" }
      })
      if (response.ok) {
        Turbo.renderStreamMessage(await response.text())
      }
    } catch (_) {
      // transient; next tick retries
    }
  }
}
