import { Controller } from "@hotwired/stimulus"
// Import from the pinned "chart.js" bundle (not "chart.js/auto", which isn't a
// pinned specifier) and register all components ourselves.
import { Chart, registerables } from "chart.js"
Chart.register(...registerables)

// Renders the per-service CPU% and Memory line charts from the metrics JSON
// endpoint. Re-fetches on range change and polls every 30s (matching the
// collection cadence) to keep the charts live. A category x-axis with
// pre-formatted time labels avoids the time-scale date-adapter dependency.
export default class extends Controller {
  static targets = ["cpu", "mem", "range"]
  static values = {
    url: String,
    range: { type: String, default: "6h" },
    interval: { type: Number, default: 30000 }
  }

  connect() {
    this.cssVar = (name) =>
      getComputedStyle(this.element).getPropertyValue(name).trim()
    this.accent = this.cssVar("--accent") || "#3a6df0"
    this.grid = this.cssVar("--border") || "rgba(127,127,127,0.15)"
    this.tick = this.cssVar("--text-faint") || "#919aa8"

    this.cpuChart = this.buildChart(this.cpuTarget, {
      label: "CPU %",
      formatter: (v) => `${Math.round(v)}%`,
      suggestedMin: 0
    })
    this.memChart = this.buildChart(this.memTarget, {
      label: "Memory",
      formatter: (v) => this.humanBytes(v),
      suggestedMin: 0
    })

    this.load()
    this.timer = setInterval(() => this.load(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
    this.cpuChart?.destroy()
    this.memChart?.destroy()
  }

  // Triggered by the range selector buttons (data-action change/click).
  selectRange(event) {
    const range = event.params?.range || event.target.value
    if (!range || range === this.rangeValue) return
    this.rangeValue = range
    if (this.hasRangeTarget) {
      this.rangeTargets.forEach((b) =>
        b.classList.toggle("is-active", b.dataset.chartRangeParam === range)
      )
    }
    this.load()
  }

  async load() {
    if (document.hidden || !this.hasUrlValue) return
    try {
      const url = `${this.urlValue}?range=${encodeURIComponent(this.rangeValue)}`
      const response = await fetch(url, { headers: { Accept: "application/json" } })
      if (!response.ok) return
      const data = await response.json()
      this.apply(this.cpuChart, data.labels, data.cpu)
      this.apply(this.memChart, data.labels, data.mem)
    } catch (_) {
      // transient; next tick retries
    }
  }

  apply(chart, labels, values) {
    chart.data.labels = labels
    chart.data.datasets[0].data = values
    chart.update("none")
  }

  buildChart(canvas, { label, formatter, suggestedMin }) {
    return new Chart(canvas, {
      type: "line",
      data: {
        labels: [],
        datasets: [
          {
            label,
            data: [],
            borderColor: this.accent,
            backgroundColor: this.fade(this.accent, 0.12),
            borderWidth: 1.5,
            pointRadius: 0,
            pointHoverRadius: 3,
            tension: 0.25,
            fill: true,
            spanGaps: true
          }
        ]
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: false,
        interaction: { mode: "index", intersect: false },
        plugins: {
          legend: { display: false },
          tooltip: {
            callbacks: { label: (ctx) => `${label}: ${formatter(ctx.parsed.y)}` }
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
              maxTicksLimit: 8
            }
          },
          y: {
            suggestedMin,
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

  // Turn a hex/rgb accent into a translucent rgba for the area fill.
  fade(color, alpha) {
    const c = color.startsWith("#") ? this.hexToRgb(color) : color
    if (c.startsWith("rgb(")) return c.replace("rgb(", "rgba(").replace(")", `, ${alpha})`)
    return `rgba(58, 109, 240, ${alpha})`
  }

  hexToRgb(hex) {
    const h = hex.replace("#", "")
    const full = h.length === 3 ? h.split("").map((x) => x + x).join("") : h
    const num = parseInt(full, 16)
    return `rgb(${(num >> 16) & 255}, ${(num >> 8) & 255}, ${num & 255})`
  }
}
