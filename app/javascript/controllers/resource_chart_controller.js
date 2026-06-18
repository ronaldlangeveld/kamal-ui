import { Controller } from "@hotwired/stimulus"
// Import from the pinned "chart.js" bundle (not "chart.js/auto", which isn't a
// pinned specifier) and register all components ourselves.
import { Chart, registerables } from "chart.js"
Chart.register(...registerables)

// Dashboard-wide resource chart: a ranked horizontal bar chart of every running
// container's current CPU% or Memory. Fetches /resources (latest sample per
// running container), sorts descending by the selected metric, colors each bar
// by its service (stable hashed hue) and polls every 30s. The CPU/Memory toggle
// re-sorts and re-renders from the already-fetched data without a refetch.
//
// Updates the chart in place (chart.update("none")) — no destroy/recreate — and
// pauses while the tab is hidden.
export default class extends Controller {
  static targets = ["canvas", "metricBtn", "placeholder"]
  static values = {
    url: String,
    metric: { type: String, default: "cpu" },
    interval: { type: Number, default: 30000 }
  }

  connect() {
    this.cssVar = (name) =>
      getComputedStyle(this.element).getPropertyValue(name).trim()
    this.grid = this.cssVar("--border") || "rgba(127,127,127,0.15)"
    this.tick = this.cssVar("--text-faint") || "#919aa8"

    this.containers = [] // last fetched payload, sorted/re-rendered client-side
    this.chart = this.buildChart()

    this.syncButtons()
    this.load()
    this.timer = setInterval(() => this.load(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
    this.chart?.destroy()
    this.chart = null
  }

  // CPU/Memory toggle — re-sort + re-render from the data we already have.
  selectMetric(event) {
    const metric = event.params?.metric || event.target.value
    if (!metric || metric === this.metricValue) return
    this.metricValue = metric
    this.syncButtons()
    this.render()
  }

  syncButtons() {
    if (!this.hasMetricBtnTarget) return
    this.metricBtnTargets.forEach((b) =>
      b.classList.toggle("is-active", b.dataset.resourceChartMetricParam === this.metricValue)
    )
  }

  async load() {
    if (document.hidden || !this.hasUrlValue) return
    try {
      const response = await fetch(this.urlValue, {
        headers: { Accept: "application/json" }
      })
      if (!response.ok) return
      const data = await response.json()
      this.containers = Array.isArray(data.containers) ? data.containers : []
      this.render()
    } catch (_) {
      // transient; next tick retries
    }
  }

  render() {
    const empty = this.containers.length === 0
    this.toggleEmpty(empty)
    if (empty) {
      this.apply([], [], [])
      return
    }

    const metric = this.metricValue
    const sorted = [...this.containers].sort(
      (a, b) => this.value(b, metric) - this.value(a, metric)
    )

    const labels = sorted.map((c) => this.truncate(c.label || "", 26))
    const values = sorted.map((c) => this.value(c, metric))
    const colors = sorted.map((c) => this.serviceColor(c.service))

    this.fullLabels = sorted // tooltip reads the un-truncated source
    this.apply(labels, values, colors)
  }

  apply(labels, values, colors) {
    this.chart.data.labels = labels
    this.chart.data.datasets[0].data = values
    this.chart.data.datasets[0].backgroundColor = colors
    this.chart.data.datasets[0].borderColor = colors
    this.chart.options.scales.x.ticks.callback = (v) => this.formatAxis(v)
    this.chart.update("none")
  }

  toggleEmpty(isEmpty) {
    if (this.hasPlaceholderTarget) this.placeholderTarget.hidden = !isEmpty
    if (this.hasCanvasTarget) this.canvasTarget.hidden = isEmpty
  }

  value(container, metric) {
    const raw = metric === "mem" ? container.mem : container.cpu
    return raw == null ? 0 : Number(raw)
  }

  formatAxis(v) {
    return this.metricValue === "mem" ? this.humanBytes(v) : `${Math.round(v)}%`
  }

  buildChart() {
    return new Chart(this.canvasTarget, {
      type: "bar",
      data: { labels: [], datasets: [{ data: [], borderWidth: 1, borderRadius: 3, maxBarThickness: 22 }] },
      options: {
        indexAxis: "y",
        responsive: true,
        maintainAspectRatio: false,
        animation: false,
        plugins: {
          legend: { display: false },
          tooltip: {
            callbacks: {
              title: (items) => {
                const row = this.fullLabels?.[items[0].dataIndex]
                return row ? row.label : items[0].label
              },
              label: (ctx) => {
                const row = this.fullLabels?.[ctx.dataIndex]
                const service = row?.service ? `${row.service} · ` : ""
                return `${service}${this.formatAxis(ctx.parsed.x)}`
              }
            }
          }
        },
        scales: {
          x: {
            beginAtZero: true,
            grid: { color: this.grid, drawTicks: false },
            border: { display: false },
            ticks: {
              color: this.tick,
              font: { size: 10 },
              maxTicksLimit: 5,
              callback: (v) => this.formatAxis(v)
            }
          },
          y: {
            grid: { display: false },
            border: { display: false },
            ticks: { color: this.tick, font: { size: 10 }, autoSkip: false }
          }
        }
      }
    })
  }

  // Stable per-service color from a simple string hash, kept inside the lotus
  // palette's cool band (mint → teal → deep teal-blue) so every bar harmonizes
  // with the accent instead of clashing. Each service still gets its own stable
  // hue/shade so containers of one app share a color and apps stay distinct.
  serviceColor(service) {
    const str = String(service || "")
    let hash = 0
    for (let i = 0; i < str.length; i++) {
      hash = (hash * 31 + str.charCodeAt(i)) | 0
    }
    const h = ((hash % 1000) + 1000) % 1000
    const hue = 150 + (h % 60)             // 150–210°: green-teal → teal → teal-blue
    const sat = 46 + ((h >> 3) % 22)       // 46–68%
    const light = 40 + ((h >> 6) % 14)     // 40–54%
    return `hsl(${hue}, ${sat}%, ${light}%)`
  }

  truncate(text, max) {
    return text.length > max ? `${text.slice(0, max - 1)}…` : text
  }

  humanBytes(bytes) {
    if (bytes == null) return "—"
    const units = ["B", "KB", "MB", "GB", "TB"]
    let n = Number(bytes)
    let i = 0
    while (n >= 1024 && i < units.length - 1) {
      n /= 1024
      i++
    }
    const rounded = n >= 100 || i === 0 ? Math.round(n) : Math.round(n * 10) / 10
    return `${rounded} ${units[i]}`
  }
}
