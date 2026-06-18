# frozen_string_literal: true

require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  # Regression: Time.zone.parse returns nil (not a raise) for blank/unparseable
  # input, so request_time must guard it — a bad proxy-log timestamp shouldn't
  # 500 the Requests page.
  test "request_time never raises on blank/nil/garbage timestamps" do
    assert_equal "", request_time(nil)
    assert_equal "", request_time("")
    assert_equal "not-a-date", request_time("not-a-date")
    assert_nothing_raised { request_time("2026-13-99") } # valid format, out of range
  end

  test "request_time formats a valid ISO timestamp as HH:MM:SS" do
    assert_match(/\A\d{2}:\d{2}:\d{2}\z/, request_time("2026-06-18T09:10:11Z"))
  end

  test "status_tone maps HTTP status classes to pill tones" do
    assert_equal "running", status_tone(204)
    assert_equal "off",     status_tone(301)
    assert_equal "warning", status_tone(404)
    assert_equal "error",   status_tone(503)
    assert_equal "neutral", status_tone(nil)
  end

  test "request_duration humanizes milliseconds" do
    assert_equal "12 ms",   request_duration(12.4)
    assert_equal "1.48 s",  request_duration(1480)
    assert_equal "0 ms",    request_duration(nil)
  end

  test "slow_request? flags durations at/over the 1s threshold" do
    assert_not slow_request?(999)
    assert slow_request?(1000)
    assert slow_request?(2500)
    assert_not slow_request?(nil)
  end

  test "status_class buckets HTTP codes into their class label" do
    assert_equal "2xx", status_class(204)
    assert_equal "3xx", status_class(301)
    assert_equal "4xx", status_class(404)
    assert_equal "5xx", status_class(503)
    assert_equal "other", status_class(nil)
    assert_equal "other", status_class(999)
  end

  test "request_stats rolls up counts and durations, safe on empty" do
    empty = request_stats([])
    assert_equal 0, empty[:total]
    assert_equal 0.0, empty[:avg_ms]
    assert_equal 0.0, empty[:max_ms]
    assert_equal 0.0, empty[:error_rate]

    reqs = [
      { status: 200, duration_ms: 10.0 },
      { status: 200, duration_ms: 30.0 },
      { status: 301, duration_ms: 5.0 },
      { status: 404, duration_ms: 50.0 },
      { status: 500, duration_ms: 100.0 },
      # A row with no duration (defensive: parser yields 0.0, but a nil must not
      # be counted into the average) — still counts toward total + status class.
      { status: 200, duration_ms: nil }
    ]
    stats = request_stats(reqs)
    assert_equal 6, stats[:total]
    assert_equal 3, stats[:by_class]["2xx"]
    assert_equal 1, stats[:by_class]["3xx"]
    assert_equal 1, stats[:by_class]["4xx"]
    assert_equal 1, stats[:by_class]["5xx"]
    # avg over the 5 rows WITH a duration (the nil row is skipped): 195/5 = 39.
    assert_in_delta 39.0, stats[:avg_ms], 0.01
    assert_in_delta 100.0, stats[:max_ms], 0.01
    # 2 of 6 are 4xx/5xx → 33.3% error rate.
    assert_in_delta 33.33, stats[:error_rate], 0.01
  end

  test "activity_day_label is friendly for today/yesterday, dated otherwise" do
    assert_equal "Today", activity_day_label(Time.current)
    assert_equal "Yesterday", activity_day_label(1.day.ago)
    older = Time.zone.local(2026, 6, 10, 9, 0, 0)
    assert_equal older.to_date.strftime("%a, %b %-d"), activity_day_label(older)
  end

  test "app_vitals sums running replicas + current cpu/memory, ignoring stopped" do
    up1  = container("blog-web-1", status: "running")
    up2  = container("blog-web-2", status: "running")
    down = container("blog-web-3", status: "exited")
    role = Topology::Role.new(name: "web", containers: [ up1, up2, down ])
    app  = Topology::App.new(service: "blog", destination: "production", roles: [ role ])

    stats = {
      "blog-web-1" => { cpu_pct: 20.0, mem_bytes: 100 },
      "blog-web-2" => { cpu_pct: 30.0, mem_bytes: 200 }
      # blog-web-3 (stopped) intentionally has no sample
    }

    v = app_vitals(app, stats)
    assert_equal 2, v[:running]
    assert_equal 3, v[:total]
    # A role with at least one non-running container is NOT down while others run.
    assert_not v[:down]
    assert_in_delta 50.0, v[:cpu_pct], 0.01
    assert_equal 300, v[:mem_bytes]
  end

  test "app_vitals reports nil cpu/memory when no samples are present" do
    up   = container("api-web-1", status: "running")
    role = Topology::Role.new(name: "web", containers: [ up ])
    app  = Topology::App.new(service: "api", destination: "production", roles: [ role ])

    v = app_vitals(app, {})
    assert_equal 1, v[:running]
    assert_nil v[:cpu_pct]
    assert_nil v[:mem_bytes]
  end

  private

  def container(id, status:, role: "web", service: "blog")
    Topology::Container.new(
      id: id, status: status, role: role, service: service, kind: "app",
      destination: "production", started_at: Time.current,
      short_name: id, version: id, image: "img:#{id}"
    )
  end
end
