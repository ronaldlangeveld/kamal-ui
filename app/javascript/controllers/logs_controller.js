import { Controller } from "@hotwired/stimulus"

// Live container log panel. Polls the logs endpoint (Turbo-stream replacing the
// body) while "follow" is on, supports a configurable tail (200/1000/5000/All),
// and a client-side substring filter. Polling is gated on follow: turn it off to
// freeze the view and read history without the tail being re-pulled every tick.
export default class extends Controller {
  static targets = ["body", "follow", "filter"]
  static values = {
    url: String,
    interval: { type: Number, default: 5000 },
    tail: { type: String, default: "200" },
    following: { type: Boolean, default: true }
  }

  connect() {
    this.renderFollow()
    this.applyFilter()
    this.scrollToBottom()
    if (this.followingValue) this.start()
  }

  disconnect() {
    this.stop()
  }

  // ---- polling --------------------------------------------------------------

  start() {
    this.stop()
    this.timer = setInterval(() => this.poll(), this.intervalValue)
  }

  stop() {
    if (this.timer) clearInterval(this.timer)
    this.timer = null
  }

  async poll() {
    if (document.hidden || !this.hasUrlValue) return
    try {
      const response = await fetch(this.requestUrl(), {
        headers: { Accept: "text/vnd.turbo-stream.html" }
      })
      if (response.ok) {
        Turbo.renderStreamMessage(await response.text())
        this.applyFilter()
        if (this.followingValue) this.scrollToBottom()
      }
    } catch (_) {
      // transient; next tick retries
    }
  }

  // Merge the current tail onto the configured URL (which already carries the
  // container + format params) without clobbering them.
  requestUrl() {
    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("tail", this.tailValue)
    return url.toString()
  }

  // ---- tail selector --------------------------------------------------------

  setTail(event) {
    this.tailValue = event.params.tail
    this.markActiveTail(event.currentTarget)
    // Big/unbounded tails are for inspecting history — don't re-pull them every
    // tick. Drop follow so we load once and freeze.
    if (this.tailValue === "all" || this.tailValue === "5000") {
      this.setFollowing(false)
    }
    this.poll()
  }

  markActiveTail(active) {
    this.element
      .querySelectorAll(".logs__tail-btn")
      .forEach((btn) => btn.classList.toggle("is-active", btn === active))
  }

  // ---- follow ---------------------------------------------------------------

  toggleFollow() {
    this.setFollowing(!this.followingValue)
    if (this.followingValue) this.scrollToBottom()
  }

  setFollowing(on) {
    this.followingValue = on
    this.renderFollow()
    if (on) this.start()
    else this.stop()
  }

  renderFollow() {
    const sw = this.hasFollowTarget && this.followTarget.querySelector(".switch")
    if (!sw) return
    sw.classList.toggle("is-on", this.followingValue)
    sw.setAttribute("aria-checked", String(this.followingValue))
  }

  // ---- filter ---------------------------------------------------------------

  applyFilter() {
    if (!this.hasBodyTarget) return
    const q = (this.hasFilterTarget ? this.filterTarget.value : "").trim().toLowerCase()
    this.bodyTarget.querySelectorAll(".logline").forEach((row) => {
      const hit = q === "" || row.textContent.toLowerCase().includes(q)
      row.hidden = !hit
    })
  }

  // ---- helpers --------------------------------------------------------------

  scrollToBottom() {
    if (this.hasBodyTarget) this.bodyTarget.scrollTop = this.bodyTarget.scrollHeight
  }
}
