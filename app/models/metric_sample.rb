# frozen_string_literal: true

# A single resource-usage reading for one container at one sampling tick.
#
# MetricsCollectionJob writes one row per RUNNING app container every ~30s, with
# every row in a run sharing the same `recorded_at` (so per-tick aggregation
# across a service's containers is exact). Two read paths consume these:
#
#   * latest_by_container — the dashboard/app Usage column (latest row per id).
#   * series_for          — the per-service CPU/Memory charts (aggregate + bucket).
#
# Rows older than the retention window are pruned by the job after each run.
class MetricSample < ApplicationRecord
  # Most-recent sample per container, shaped like DockerClient#stats so the
  # existing Usage cell (_container_row) renders unchanged.
  #
  # @param container_ids [Array<String>]
  # @return [Hash{String=>Hash}] id => { cpu_pct:, mem_bytes:, mem_limit:, mem_pct: }
  def self.latest_by_container(container_ids)
    ids = Array(container_ids).compact.uniq
    return {} if ids.empty?

    # One row per container: the newest by recorded_at (id tie-break for stability).
    rows = from(
      ranked(ids).arel.as(table_name)
    ).where(rn: 1)

    rows.each_with_object({}) do |row, acc|
      limit = row.mem_limit.to_i
      mem_pct = limit.positive? ? row.mem_bytes.to_f / limit * 100 : nil
      acc[row.container_id] = {
        cpu_pct: row.cpu_pct,
        mem_bytes: row.mem_bytes,
        mem_limit: row.mem_limit,
        mem_pct: mem_pct
      }
    end
  end

  # Per-service, bucketed time series for the charts.
  #
  # Semantics: at each tick (rows sharing a recorded_at) the service total is
  # SUM(cpu_pct) and SUM(mem_bytes) across its containers; those tick-totals are
  # then grouped into `bucket_seconds` windows and AVG'd within each bucket.
  #
  # @return [Array<Hash>] ordered [{ t: <epoch int>, cpu: <float>, mem: <int bytes> }, …]
  def self.series_for(service:, since:, bucket_seconds:)
    bucket = bucket_seconds.to_i
    bucket = 30 if bucket <= 0

    # Inner: per-tick service totals (sum across the service's containers).
    # Outer: bucket those ticks and average within each window.
    sql = <<~SQL.squish
      SELECT bucket AS t,
             AVG(tick_cpu) AS cpu,
             AVG(tick_mem) AS mem
      FROM (
        SELECT recorded_at,
               (CAST(strftime('%s', recorded_at) AS INTEGER) / :bucket) * :bucket AS bucket,
               SUM(cpu_pct)  AS tick_cpu,
               SUM(mem_bytes) AS tick_mem
        FROM metric_samples
        WHERE service = :service AND recorded_at >= :since
        GROUP BY recorded_at
      )
      GROUP BY bucket
      ORDER BY bucket ASC
    SQL

    binds = { service: service, since: since.utc, bucket: bucket }
    connection.select_all(sanitize_sql_array([ sql, binds ])).map do |row|
      {
        t: row["t"].to_i,
        cpu: row["cpu"].nil? ? nil : row["cpu"].to_f,
        mem: row["mem"].nil? ? nil : row["mem"].to_f.round
      }
    end
  end

  # Latest sample per *currently-running* container, for the dashboard-wide
  # resource chart. "Running" is inferred purely from the data (no Docker call):
  # a container is considered running if its newest sample was recorded within
  # `within` seconds of now — i.e. the 30s collector is still sampling it. A
  # container that stopped (its samples aged out of the window) drops off.
  #
  # The inner query first restricts to fresh rows (recorded_at >= now - within),
  # then window-ranks them per container; rn = 1 is the newest fresh row each.
  #
  # @param within [Integer] freshness window in seconds (default 90 = ~3 ticks)
  # @return [Array<Hash>] one hash per running container:
  #   { container_id:, short_name:, service:, role:, cpu_pct:, mem_bytes:, mem_limit: }
  def self.latest_running(within: 90)
    cutoff = within.to_i.seconds.ago

    fresh = where(recorded_at: cutoff..).select(
      "container_id, short_name, service, role, cpu_pct, mem_bytes, mem_limit",
      "ROW_NUMBER() OVER (PARTITION BY container_id ORDER BY recorded_at DESC, id DESC) AS rn"
    )

    from(fresh.arel.as(table_name)).where(rn: 1).map do |row|
      {
        container_id: row.container_id,
        short_name: row.short_name,
        service: row.service,
        role: row.role,
        cpu_pct: row.cpu_pct,
        mem_bytes: row.mem_bytes,
        mem_limit: row.mem_limit
      }
    end
  end

  # Retention: drop samples older than the cutoff. Returns rows deleted.
  def self.prune!(older_than:)
    where(recorded_at: ...older_than).delete_all
  end

  # Window-ranked rows for the given ids (rn = 1 is the newest per container).
  def self.ranked(ids)
    select(
      "container_id, cpu_pct, mem_bytes, mem_limit",
      "ROW_NUMBER() OVER (PARTITION BY container_id ORDER BY recorded_at DESC, id DESC) AS rn"
    ).where(container_id: ids)
  end
  private_class_method :ranked
end
