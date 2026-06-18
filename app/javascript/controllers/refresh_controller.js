import { Controller } from "@hotwired/stimulus"

// Periodically reloads the enclosing Turbo Frame so the dashboard / app state
// stays live. Pauses while the tab is hidden to avoid hammering the host.
//
// Turbo reloads a frame by replacing its whole subtree (deleteContents + append),
// which makes the browser re-lay-out the page and lose its scroll position — a
// jarring "bounce" every few seconds, worst when you're reading the logs/charts
// that sit below the frame. We take over the frame's render
// (turbo:before-frame-render → detail.render): skip it entirely when nothing
// changed, and otherwise swap the content and pin the scroll in the SAME
// synchronous step, so the page never jumps.
export default class extends Controller {
  static values = { interval: { type: Number, default: 5000 }, url: String }

  connect() {
    this.steadyRender = this.steadyRender.bind(this)
    this.element.addEventListener("turbo:before-frame-render", this.steadyRender)
    this.timer = setInterval(() => this.reload(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
    this.element.removeEventListener("turbo:before-frame-render", this.steadyRender)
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

  // Replace Turbo's default frame render (full subtree replace) with a
  // scroll-stable one. Runs on every auto-reload of this frame.
  steadyRender(event) {
    event.detail.render = (currentElement, newElement) => {
      // Identical to what's already on screen — the common case between ticks.
      // Touch nothing: no reflow, no scroll jump, and focus/hover on the frame's
      // own controls is preserved.
      if (newElement.innerHTML === currentElement.innerHTML) return

      // Content changed: swap and restore the scroll synchronously, so the
      // browser never paints an intermediate (empty/short) frame to clamp the
      // scroll against.
      const { scrollX, scrollY } = window
      currentElement.replaceChildren(...newElement.childNodes)
      if (window.scrollX !== scrollX || window.scrollY !== scrollY) {
        window.scrollTo(scrollX, scrollY)
      }
    }
  }
}
