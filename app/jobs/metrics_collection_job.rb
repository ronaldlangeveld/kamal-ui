# frozen_string_literal: true

# Samples per-container CPU/memory for the CURRENT running app containers and
# writes one metric_samples row each, then prunes beyond the retention window.
#
# Scheduled every 30s via config/recurring.yml (Solid Queue recurring). It must
# never raise — a recurring task that dies stops getting rescheduled — so a
# Docker hiccup is logged and swallowed. Runnable by hand in dev with:
#
#   MetricsCollectionJob.perform_now
#
class MetricsCollectionJob < ApplicationJob
  queue_as :default

  RETENTION = 30.days

  def perform
    docker = DockerClient.build

    # Current running app containers across every app/role.
    running = docker.apps.flat_map { |a| a.roles.flat_map(&:containers) }.select(&:running?)
    if running.any?
      stats = docker.stats_for(running)
      recorded_at = Time.current # one shared tick timestamp for the whole run

      rows = running.filter_map do |c|
        s = stats[c.id]
        next unless s

        {
          service: c.service,
          role: c.role,
          container_id: c.id,
          short_name: c.short_name,
          cpu_pct: s[:cpu_pct],
          mem_bytes: s[:mem_bytes],
          mem_limit: s[:mem_limit],
          recorded_at: recorded_at
        }
      end

      MetricSample.insert_all(rows) if rows.any?
    end

    MetricSample.prune!(older_than: RETENTION.ago)
  rescue StandardError => e
    # A recurring task must survive transient Docker/DB errors.
    Rails.logger.warn("[MetricsCollectionJob] skipped: #{e.class}: #{e.message}")
    nil
  end
end
