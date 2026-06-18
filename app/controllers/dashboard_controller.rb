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

  # Cap on the number of containers returned by #resources so a host running
  # hundreds of containers still renders a sane chart.
  RESOURCE_CAP = 25

  # JSON for the dashboard-wide resource chart: the latest CPU/Memory reading per
  # currently-running container (pure DB, see MetricSample.latest_running). The
  # client sorts and colors, so we don't order here — but we DO cap to the top
  # RESOURCE_CAP, ranked by the heavier of each container's two metrics
  # (CPU% normalized /100, memory normalized against its limit), so the most
  # significant consumers survive the cut. `truncated` flags when the cap bit.
  def resources
    rows = MetricSample.latest_running
    total = rows.size

    top = rows.sort_by { |r| -resource_weight(r) }.first(RESOURCE_CAP)

    render json: {
      containers: top.map do |r|
        {
          id: r[:container_id],
          label: r[:short_name],
          service: r[:service],
          cpu: r[:cpu_pct],
          mem: r[:mem_bytes]
        }
      end,
      truncated: total > RESOURCE_CAP,
      total: total
    }
  end

  private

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
