# frozen_string_literal: true

class DashboardController < ApplicationController
  def index
    @current_nav = :dashboard
    @apps        = docker.apps
    @accessories = docker.accessories
    @proxy       = docker.proxy

    # CPU/memory for the running app containers shown in the crow. Read from the
    # latest persisted samples (written every 30s by MetricsCollectionJob) — no
    # live Docker call on render. A container with no sample yet renders as "—".
    running = @apps.flat_map { |a| a.roles.flat_map(&:containers) }.select(&:running?)
    @stats  = MetricSample.latest_by_container(running.map(&:id))
  end

  # Cap on the number of container lines the fleet chart draws so a host running
  # hundreds of containers still renders a readable chart.
  RESOURCE_CAP = 25

  # The fleet chart's window + bucket. 30 minutes at 30s buckets ≈ 60 points per
  # line, matching the collector's cadence so each tick is its own point.
  SERIES_WINDOW = 30.minutes
  SERIES_BUCKET = 30

  # JSON for the dashboard fleet chart: a last-30-minutes CPU/Memory time series,
  # one entry per currently-running container (MetricSample.latest_running gives
  # the live set + labels). We cap to the top RESOURCE_CAP by the heavier of each
  # container's two metrics so the most significant consumers survive the cut,
  # then fetch their per-bucket series and align every line to one evenly-spaced
  # bucket grid (missing buckets are null, drawn as gaps). `truncated` flags the
  # cap.
  def resource_series
    running = MetricSample.latest_running
    total = running.size
    top = running.sort_by { |r| -resource_weight(r) }.first(RESOURCE_CAP)
    ids = top.map { |r| r[:container_id] }

    since = SERIES_WINDOW.ago
    rows = MetricSample.series_by_container(
      container_ids: ids, since: since, bucket_seconds: SERIES_BUCKET
    )

    buckets = bucket_grid(since)
    slot = buckets.each_with_index.to_h # bucket epoch => grid index

    # container_id => { cpu: [...], mem: [...] }, both pre-sized to the grid.
    series = ids.index_with { { cpu: Array.new(buckets.size), mem: Array.new(buckets.size) } }
    rows.each do |r|
      i = slot[r[:t]]
      next unless i
      series[r[:container_id]][:cpu][i] = r[:cpu]
      series[r[:container_id]][:mem][i] = r[:mem]
    end

    render json: {
      labels: buckets.map { |b| Time.zone.at(b).strftime("%H:%M") },
      containers: top.map do |r|
        line = series[r[:container_id]]
        { id: r[:container_id], label: r[:short_name], service: r[:service],
          cpu: line[:cpu], mem: line[:mem] }
      end,
      truncated: total > RESOURCE_CAP,
      total: total
    }
  end

  private

  # Evenly-spaced bucket epochs from `since` to now, floored to SERIES_BUCKET so
  # they line up with series_by_container's bucket math. Gives the chart a uniform
  # x-axis even when some buckets have no samples.
  def bucket_grid(since)
    step  = SERIES_BUCKET
    start = (since.to_i / step) * step
    last  = (Time.current.to_i / step) * step
    (start..last).step(step).to_a
  end

  # Rank weight for the top-N cap: the larger of CPU% (0..~1+) and memory used as
  # a fraction of its limit (0..1). Both normalized so neither metric dominates
  # purely by unit scale; missing values count as 0.
  def resource_weight(row)
    cpu_norm = row[:cpu_pct].to_f / 100.0
    limit = row[:mem_limit].to_i
    mem_norm = limit.positive? ? row[:mem_bytes].to_f / limit : 0.0
    [ cpu_norm, mem_norm ].max
  end
end
