import { Controller } from "@hotwired/stimulus"

// Auto-dismisses toasts after a delay and wires their close button.
export default class extends Controller {
  static values = { ttl: { type: Number, default: 6000 } }

  connect() {
    this.observer = new MutationObserver((mutations) => {
      mutations.forEach((m) => m.addedNodes.forEach((n) => this.schedule(n)))
    })
    this.observer.observe(this.element, { childList: true })
    this.element.querySelectorAll(".toast").forEach((t) => this.schedule(t))
  }

  disconnect() {
    this.observer?.disconnect()
  }

  schedule(node) {
    if (!(node instanceof HTMLElement) || !node.classList.contains("toast")) return
    const close = node.querySelector(".toast__close")
    if (close) close.addEventListener("click", () => node.remove())
    setTimeout(() => node.remove(), this.ttlValue)
  }
}
