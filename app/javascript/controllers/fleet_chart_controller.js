import { Controller } from "@hotwired/stimulus"
// Import from the pinned "chart.js" bundle (not "chart.js/auto", which isn't a
// pinned specifier) and register all components ourselves.
import { Chart, registerables } from "chart.js"
Chart.register(...registerables)

// Dashboard fleet chart: two side-by-side line charts (CPU% and Memory) showing
// the last 30 minutes for every running container — one thin line each. Fetches
// /resources (a shared-grid time series, see DashboardController#resource_series),
// colors each container with a stable hue from the lotus cool band, and polls
// every 30s. Updates in place (chart.update("none")) and pauses while the tab is
// hidden. Lives OUTSIDE the dashboard's 5s auto-refresh frame so it isn't torn
// down on each reload.
export default class extends Controller {
  static targets = ["cpu", "mem", "charts", "placeholder"]
  static values = {
    url: String,
    interval: { type: Number, default: 30000 }
  }

  connect() {
    this.cssVar = (name) =>
      getComputedStyle(this.element).getPropertyValue(name).trim()
    this.grid = this.cssVar("--border") || "rgba(127,127,127,0.15)"
    this.tick = this.cssVar("--text-faint") || "#919aa8"

    this.cpuChart = this.buildChart(this.cpuTarget, (v) => `${Math.round(v)}%`)
    this.memChart = this.buildChart(this.memTarget, (v) => this.humanBytes(v))

    this.load()
    this.timer = setInterval(() => this.load(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
    this.cpuChart?.destroy()
    this.memChart?.destroy()
    this.cpuChart = this.memChart = null
  }

  async load() {
    if (document.hidden || !this.hasUrlValue) return
    try {
      const response = await fetch(this.urlValue, {
        headers: { Accept: "application/json" }
      })
      if (!response.ok) return
      const data = await response.json()
      this.render(data)
    } catch (_) {
      // transient; next tick retries
    }
  }

  render(data) {
    const containers = Array.isArray(data.containers) ? data.containers : []
    const empty = containers.length === 0
    this.toggleEmpty(empty)
    if (empty) return

    const labels = Array.isArray(data.labels) ? data.labels : []
    this.apply(this.cpuChart, labels, containers, "cpu")
    this.apply(this.memChart, labels, containers, "mem")
  }

  apply(chart, labels, containers, key) {
    chart.data.labels = labels
    chart.data.datasets = containers.map((c) => this.dataset(c, key))
    chart.update("none")
  }

  // One container → one line. Colored by container id so each line is distinct
  // yet stays in the palette; the same id gets the same color in both charts so
  // a container is easy to track across CPU and Memory.
  dataset(container, key) {
    const color = this.lineColor(container.id || container.label)
    return {
      label: container.label || "",
      service: container.service || "",
      data: Array.isArray(container[key]) ? container[key] : [],
      borderColor: color,
      backgroundColor: color,
      borderWidth: 1.5,
      pointRadius: 0,
      pointHoverRadius: 4,
      pointHoverBorderWidth: 0,
      tension: 0.35,
      fill: false,
      spanGaps: true
    }
  }

  toggleEmpty(isEmpty) {
    if (this.hasPlaceholderTarget) this.placeholderTarget.hidden = !isEmpty
    if (this.hasChartsTarget) this.chartsTarget.hidden = isEmpty
  }

  buildChart(canvas, formatter) {
    return new Chart(canvas, {
      type: "line",
      data: { labels: [], datasets: [] },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: false,
        // Many overlapping lines: highlight just the nearest one on hover rather
        // than a wall of every series at that x.
        interaction: { mode: "nearest", intersect: false },
        elements: { line: { borderCapStyle: "round", borderJoinStyle: "round" } },
        plugins: {
          legend: { display: false },
          tooltip: {
            callbacks: {
              title: (items) => items[0]?.dataset.label || "",
              label: (ctx) => {
                const svc = ctx.dataset.service ? `${ctx.dataset.service} · ` : ""
                return `${svc}${formatter(ctx.parsed.y)}`
              }
            }
          }
        },
        scales: {
          x: {
            grid: { color: this.grid, drawTicks: false },
            border: { display: false },
            ticks: {
              color: this.tick,
              font: { size: 10 },
              maxRotation: 0,
              autoSkip: true,
              maxTicksLimit: 6
            }
          },
          y: {
            beginAtZero: true,
            grid: { color: this.grid, drawTicks: false },
            border: { display: false },
            ticks: {
              color: this.tick,
              font: { size: 10 },
              maxTicksLimit: 5,
              callback: (v) => formatter(v)
            }
          }
        }
      }
    })
  }

  // Stable per-container color from a simple string hash, kept inside the lotus
  // palette's cool band (mint → teal → teal-blue) so every line harmonizes with
  // the accent instead of clashing.
  lineColor(seed) {
    const str = String(seed || "")
    let hash = 0
    for (let i = 0; i < str.length; i++) {
      hash = (hash * 31 + str.charCodeAt(i)) | 0
    }
    const h = ((hash % 1000) + 1000) % 1000
    const hue = 150 + (h % 60)             // 150–210°: green-teal → teal → teal-blue
    const sat = 48 + ((h >> 3) % 22)       // 48–70%
    const light = 42 + ((h >> 6) % 14)     // 42–56%
    return `hsl(${hue}, ${sat}%, ${light}%)`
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
