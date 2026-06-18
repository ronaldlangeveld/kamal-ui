# frozen_string_literal: true

require "test_helper"

class MetricSampleTest < ActiveSupport::TestCase
  # A fixed tick clock so bucket math is exact and deterministic.
  T0 = Time.zone.parse("2026-06-18 10:00:00")

  def sample(attrs)
    MetricSample.create!({ service: "blog", role: "web", short_name: "x", recorded_at: T0 }.merge(attrs))
  end

  test "latest_by_container returns the newest sample per id with mem_pct" do
    sample(container_id: "b1", cpu_pct: 10.0, mem_bytes: 100, mem_limit: 1000, recorded_at: T0)
    sample(container_id: "b1", cpu_pct: 30.0, mem_bytes: 300, mem_limit: 1000, recorded_at: T0 + 60)
    sample(container_id: "b2", cpu_pct: 40.0, mem_bytes: 400, mem_limit: 1000, recorded_at: T0 + 60)

    result = MetricSample.latest_by_container(%w[b1 b2 ghost])

    assert_equal %w[b1 b2], result.keys.sort
    assert_equal({ cpu_pct: 30.0, mem_bytes: 300, mem_limit: 1000, mem_pct: 30.0 }, result["b1"])
    assert_in_delta 40.0, result["b2"][:mem_pct], 0.001
    # A container with no sample is simply absent (the view renders "—").
    assert_not result.key?("ghost")
  end

  test "latest_by_container yields nil mem_pct when the limit is zero/unknown" do
    sample(container_id: "z1", cpu_pct: 5.0, mem_bytes: 100, mem_limit: 0, recorded_at: T0)
    assert_nil MetricSample.latest_by_container(%w[z1]).dig("z1", :mem_pct)
  end

  test "latest_by_container is empty for no ids" do
    assert_empty MetricSample.latest_by_container([])
  end

  test "series_for sums across a service's containers per tick, then buckets+averages" do
    # Two containers, two ticks 60s apart.
    sample(container_id: "b1", cpu_pct: 10.0, mem_bytes: 100, mem_limit: 1000, recorded_at: T0)
    sample(container_id: "b2", cpu_pct: 20.0, mem_bytes: 200, mem_limit: 1000, recorded_at: T0)
    sample(container_id: "b1", cpu_pct: 30.0, mem_bytes: 300, mem_limit: 1000, recorded_at: T0 + 60)
    sample(container_id: "b2", cpu_pct: 40.0, mem_bytes: 400, mem_limit: 1000, recorded_at: T0 + 60)

    # 30s buckets → each tick is its own bucket: SUM across containers.
    fine = MetricSample.series_for(service: "blog", since: T0 - 1, bucket_seconds: 30)
    assert_equal 2, fine.size
    assert_equal [ 30.0, 70.0 ], fine.map { |p| p[:cpu] } # 10+20, 30+40
    assert_equal [ 300, 700 ],   fine.map { |p| p[:mem] } # 100+200, 300+400
    assert_equal [ T0.to_i, (T0 + 60).to_i ], fine.map { |p| p[:t] }

    # 1h bucket → both ticks collapse into one bucket: AVG of the tick-totals.
    coarse = MetricSample.series_for(service: "blog", since: T0 - 1, bucket_seconds: 3600)
    assert_equal 1, coarse.size
    assert_in_delta 50.0, coarse.first[:cpu], 0.001 # avg(30, 70)
    assert_equal 500, coarse.first[:mem]           # avg(300, 700)
  end

  test "series_for scopes by service and the since window" do
    sample(container_id: "b1", service: "blog", cpu_pct: 10.0, mem_bytes: 100, mem_limit: 1000, recorded_at: T0)
    sample(container_id: "a1", service: "api",  cpu_pct: 99.0, mem_bytes: 999, mem_limit: 1000, recorded_at: T0)
    sample(container_id: "b1", service: "blog", cpu_pct: 50.0, mem_bytes: 500, mem_limit: 1000, recorded_at: T0 - 1.day)

    series = MetricSample.series_for(service: "blog", since: T0 - 1.hour, bucket_seconds: 30)
    assert_equal 1, series.size # the day-old row and the api row are excluded
    assert_equal 10.0, series.first[:cpu]
  end

  test "latest_running returns one recent row per still-running container" do
    now = Time.current
    # Two running containers (fresh ticks), each with an older row too.
    sample(container_id: "b1", service: "blog", role: "web", short_name: "blog-web-1",
           cpu_pct: 10.0, mem_bytes: 100, mem_limit: 1000, recorded_at: now - 60)
    sample(container_id: "b1", service: "blog", role: "web", short_name: "blog-web-1",
           cpu_pct: 33.0, mem_bytes: 300, mem_limit: 1000, recorded_at: now - 10)
    sample(container_id: "a1", service: "api", role: "web", short_name: "api-web-1",
           cpu_pct: 50.0, mem_bytes: 500, mem_limit: 2000, recorded_at: now - 5)
    # A container whose newest sample aged out of the window → excluded ("stopped").
    sample(container_id: "old1", service: "blog", role: "web", short_name: "blog-web-old",
           cpu_pct: 99.0, mem_bytes: 999, mem_limit: 1000, recorded_at: now - 5.minutes)

    rows = MetricSample.latest_running(within: 90)

    assert_equal %w[a1 b1], rows.map { |r| r[:container_id] }.sort
    b1 = rows.find { |r| r[:container_id] == "b1" }
    # Newest fresh row only, with the full label/metric shape.
    assert_equal(
      { container_id: "b1", short_name: "blog-web-1", service: "blog", role: "web",
        cpu_pct: 33.0, mem_bytes: 300, mem_limit: 1000 },
      b1
    )
  end

  test "series_by_container buckets+averages per container and scopes to the given ids" do
    # b1: two ticks in one 60s bucket (averaged), one in the next. b2: one tick.
    sample(container_id: "b1", cpu_pct: 10.0, mem_bytes: 100, mem_limit: 1000, recorded_at: T0)
    sample(container_id: "b1", cpu_pct: 20.0, mem_bytes: 200, mem_limit: 1000, recorded_at: T0 + 30)
    sample(container_id: "b1", cpu_pct: 50.0, mem_bytes: 500, mem_limit: 1000, recorded_at: T0 + 60)
    sample(container_id: "b2", cpu_pct: 80.0, mem_bytes: 800, mem_limit: 1000, recorded_at: T0)
    # c3 exists but isn't requested → excluded.
    sample(container_id: "c3", cpu_pct: 99.0, mem_bytes: 999, mem_limit: 1000, recorded_at: T0)

    rows = MetricSample.series_by_container(
      container_ids: %w[b1 b2], since: T0 - 1, bucket_seconds: 60
    )

    assert_equal %w[b1 b2], rows.map { |r| r[:container_id] }.uniq.sort
    b1 = rows.select { |r| r[:container_id] == "b1" }.sort_by { |r| r[:t] }
    assert_equal 2, b1.size
    assert_in_delta 15.0, b1.first[:cpu], 0.001 # avg(10, 20) in the first 60s bucket
    assert_equal 150, b1.first[:mem]            # avg(100, 200)
    assert_in_delta 50.0, b1.last[:cpu], 0.001  # the lone tick in the next bucket
  end

  test "series_by_container is empty for no ids" do
    sample(container_id: "b1", cpu_pct: 10.0, mem_bytes: 100, mem_limit: 1000, recorded_at: T0)
    assert_empty MetricSample.series_by_container(container_ids: [], since: T0 - 1, bucket_seconds: 30)
  end

  test "latest_running excludes everything when all samples are stale" do
    sample(container_id: "z1", cpu_pct: 5.0, mem_bytes: 100, mem_limit: 1000,
           recorded_at: 10.minutes.ago)
    assert_empty MetricSample.latest_running(within: 90)
  end

  test "prune! deletes only rows older than the cutoff" do
    old = sample(container_id: "b1", recorded_at: 40.days.ago, cpu_pct: 1.0, mem_bytes: 1, mem_limit: 1000)
    new = sample(container_id: "b1", recorded_at: 1.day.ago,  cpu_pct: 2.0, mem_bytes: 2, mem_limit: 1000)

    MetricSample.prune!(older_than: 30.days.ago)

    assert_not MetricSample.exists?(old.id)
    assert MetricSample.exists?(new.id)
  end
end
