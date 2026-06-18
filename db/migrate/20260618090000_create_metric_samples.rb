# frozen_string_literal: true

# Time-series resource samples — one row per running container per 30s tick,
# written by MetricsCollectionJob. The Usage column reads the latest row per
# container; the per-service charts aggregate+bucket these over time.
class CreateMetricSamples < ActiveRecord::Migration[8.1]
  def change
    create_table :metric_samples do |t|
      t.string  :service,      null: false
      t.string  :role
      t.string  :container_id, null: false
      t.string  :short_name
      t.float   :cpu_pct # nullable: Docker's first read has no prior sample
      t.bigint  :mem_bytes
      t.bigint  :mem_limit
      t.datetime :recorded_at, null: false
    end

    # Per-service time-range scans (charts).
    add_index :metric_samples, [ :service, :recorded_at ]
    # Pruning rows older than the retention window.
    add_index :metric_samples, :recorded_at
    # Latest-sample-per-container lookups (the Usage column).
    add_index :metric_samples, [ :container_id, :recorded_at ]
  end
end
