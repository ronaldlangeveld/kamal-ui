# frozen_string_literal: true

namespace :kamal_ui do
  desc "Create or update the single admin user from ADMIN_EMAIL / ADMIN_PASSWORD"
  task setup: :environment do
    email    = ENV["ADMIN_EMAIL"].presence
    password = ENV["ADMIN_PASSWORD"].presence

    abort "Set ADMIN_EMAIL and ADMIN_PASSWORD." unless email && password

    user = User.find_or_initialize_by(email_address: email.strip.downcase)
    user.password = password
    user.save!
    puts "Admin ready: #{user.email_address}"
  end

  desc "Backfill ~6h of synthetic metric_samples for the Fake backend (idempotent)"
  task demo_metrics: :environment do
    docker  = DockerClient.build
    running = docker.apps.flat_map { |a| a.roles.flat_map(&:containers) }.select(&:running?)

    if running.empty?
      puts "No running app containers to seed (is the Fake backend active?)."
      next
    end

    # Idempotent: wipe and reseed the whole series for these containers.
    ids = running.map(&:id)
    MetricSample.where(container_id: ids).delete_all

    now      = Time.current
    span     = 6.hours
    step     = 30.seconds            # matches the collector cadence → smooth 30-min fleet chart
    ticks    = (span / step).to_i

    rows = []
    (0..ticks).each do |i|
      # Walk backwards from now so the last tick (i = 0) lands at ≈now → the Usage
      # column shows data immediately.
      recorded_at = now - (i * step)
      phase = i.to_f / ticks * Math::PI * 6 # a few wave cycles across the window

      running.each do |c|
        seed       = c.id.to_s.bytes.sum
        # Believable wavy CPU/mem, per-container baseline seeded off the id.
        base_cpu   = 10 + (seed % 25)
        cpu_pct    = (base_cpu + 18 * (Math.sin(phase + seed) + 1) / 2).round(2)
        mem_limit  = (512 + (seed % 4) * 512) * 1_048_576
        base_mem   = (180 + (seed % 120)) * 1_000_000
        mem_bytes  = (base_mem + 60_000_000 * (Math.sin(phase * 0.5 + seed) + 1) / 2).round

        rows << {
          service: c.service, role: c.role, container_id: c.id, short_name: c.short_name,
          cpu_pct: cpu_pct, mem_bytes: mem_bytes, mem_limit: mem_limit, recorded_at: recorded_at
        }
      end
    end

    MetricSample.insert_all(rows)
    puts "Seeded #{rows.size} metric_samples across #{ids.size} containers (#{ticks + 1} ticks over 6h)."
  end
end
