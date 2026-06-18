# frozen_string_literal: true

class AppsController < ApplicationController
  # Log tail defaults. DEFAULT_TAIL is what we pull on first paint; MAX_TAIL clamps
  # the requested line count so a huge `?tail=` can't drown the browser. "All" is
  # the explicit escape hatch (see #sanitized_tail) and isn't clamped.
  DEFAULT_TAIL = 200
  MAX_TAIL     = 5000

  def show
    @current_nav = :dashboard
    @app = docker.apps.find { |a| a.service == params[:id] }
    return redirect_to(root_path, alert: "Unknown service #{params[:id]}.") unless @app

    @primary    = @app.containers.find { |c| c.role == "web" } || @app.containers.first
    @env        = @primary ? docker.env(@primary.id) : []
    @logs       = @primary ? docker.logs(@primary, tail: DEFAULT_TAIL) : []
    @log_dom_id = "logs"
    # Latest persisted samples (no live Docker call); "—" when none yet.
    @stats      = MetricSample.latest_by_container(@app.containers.select(&:running?).map(&:id))
  end

  # JSON time-series for the per-service CPU/Memory charts. Maps a `range` to a
  # since-window + bucket size chosen for ~150–250 points, then aggregates the
  # per-container samples up to the service. Memory is returned in bytes; the
  # front-end formats it. Lives outside the auto-refresh app-state frame.
  RANGES = {
    "1h"  => [ 1.hour,    30 ],
    "6h"  => [ 6.hours,   120 ],
    "24h" => [ 24.hours,  600 ],
    "7d"  => [ 7.days,    3600 ],
    "30d" => [ 30.days,   14_400 ]
  }.freeze
  DEFAULT_RANGE = "6h"

  def metrics
    app = docker.apps.find { |a| a.service == params[:id] }
    return head(:not_found) unless app

    range = RANGES.key?(params[:range]) ? params[:range] : DEFAULT_RANGE
    window, bucket = RANGES.fetch(range)
    series = MetricSample.series_for(service: app.service, since: window.ago, bucket_seconds: bucket)

    render json: {
      service: app.service,
      range: range,
      labels: series.map { |p| Time.zone.at(p[:t]).strftime(label_format(range)) },
      cpu: series.map { |p| p[:cpu] },
      mem: series.map { |p| p[:mem] }
    }
  end

  # Bulk-remove a role's retained (non-running) containers. Enqueues one
  # ContainerActionJob per container; each writes its own ActionLog + toast.
  def prune
    app = docker.apps.find { |a| a.service == params[:id] }
    return redirect_to(root_path, alert: "Unknown service #{params[:id]}.") unless app

    role = app.roles.find { |r| r.name == params[:role] }
    return redirect_to(app_path(app.service), alert: "Unknown role #{params[:role]}.") unless role

    targets = role.prunable
    targets.each do |container|
      ContainerActionJob.perform_later(
        container_id: container.id, action: "remove",
        actor: current_user.email_address, target: container.short_name
      )
    end

    redirect_to app_path(app.service),
      notice: "Pruning #{pluralize(targets.size, "retained container")} for #{role.name}."
  end

  # Polled log tail → replaces the log viewer body with the last N lines.
  def logs
    container = docker.container(params[:container])
    return head(:not_found) unless container

    @lines  = docker.logs(container, tail: sanitized_tail)
    @dom_id = "logs"

    respond_to do |format|
      format.turbo_stream
      format.html { render partial: "components/log_viewer", locals: { lines: @lines, dom_id: @dom_id } }
    end
  end

  private

  # Resolve the requested log tail. "all" → Docker returns everything it has
  # retained (bounded by the container lifetime/log rotation) and passes straight
  # through as ?tail=all. Anything else becomes an integer clamped to 1..MAX_TAIL,
  # defaulting to DEFAULT_TAIL when blank/non-numeric.
  def sanitized_tail
    raw = params[:tail].to_s
    return "all" if raw.downcase == "all"

    n = raw.to_i
    return DEFAULT_TAIL unless n.positive?

    n.clamp(1, MAX_TAIL)
  end

  # Short, range-appropriate x-axis labels (we use a category axis with
  # pre-formatted strings, avoiding Chart.js's time-scale date adapter).
  def label_format(range)
    range.in?(%w[7d 30d]) ? "%-m/%-d %H:%M" : "%H:%M"
  end
end
