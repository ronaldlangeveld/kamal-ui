# frozen_string_literal: true

require "test_helper"

# The metrics JSON endpoint + the Usage column now reading from the DB.
class MetricsTest < ActionDispatch::IntegrationTest
  test "metrics JSON returns the expected shape for a service and range" do
    sign_in

    t = Time.zone.parse("2026-06-18 10:00:00")
    MetricSample.insert_all([
      { service: "blog", role: "web", container_id: "blog-web-1", short_name: "blog-web-1",
        cpu_pct: 10.0, mem_bytes: 100_000_000, mem_limit: 1_000_000_000, recorded_at: t },
      { service: "blog", role: "web", container_id: "blog-web-2", short_name: "blog-web-2",
        cpu_pct: 20.0, mem_bytes: 200_000_000, mem_limit: 1_000_000_000, recorded_at: t }
    ])

    travel_to t + 5.minutes do
      get metrics_app_path("blog", range: "1h")
    end
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal "blog", body["service"]
    assert_equal "1h", body["range"]
    assert_equal %w[service range labels cpu mem].sort, body.keys.sort
    assert_equal body["labels"].size, body["cpu"].size
    assert_equal body["labels"].size, body["mem"].size
    # One tick at 30s buckets → one point; cpu/mem summed across the two containers.
    assert_equal [ 30.0 ], body["cpu"]
    assert_equal [ 300_000_000 ], body["mem"]
  end

  test "metrics endpoint defaults to a valid range for an unknown range param" do
    sign_in
    get metrics_app_path("blog", range: "nonsense")
    assert_response :success
    assert_equal "6h", JSON.parse(response.body)["range"]
  end

  test "metrics endpoint 404s for an unknown service" do
    sign_in
    get metrics_app_path("nope")
    assert_response :not_found
  end

  test "app detail renders the Resources charts section outside the app-state frame" do
    sign_in
    get app_path("blog")
    assert_response :success
    # The chart controller mount and both canvases are present...
    assert_select "[data-controller=chart][data-chart-url-value=?]", metrics_app_path("blog")
    assert_select "canvas[data-chart-target=cpu]"
    assert_select "canvas[data-chart-target=mem]"
    # ...and they live OUTSIDE the auto-refresh app-state frame (so they aren't
    # torn down every 5s): the chart mount sits after the frame's closing tag.
    frame_open  = response.body.index('<turbo-frame id="app-state"')
    frame_close = response.body.index("</turbo-frame>", frame_open)
    chart_at    = response.body.index('data-controller="chart"')
    assert frame_open && frame_close && chart_at
    assert chart_at > frame_close, "charts must render after the app-state frame closes"
  end

  test "Usage column reads CPU% from the latest DB sample" do
    sign_in
    MetricSample.insert_all([
      { service: "blog", role: "web", container_id: "blog-web-1", short_name: "blog-web-1",
        cpu_pct: 42.0, mem_bytes: 123_000_000, mem_limit: 1_000_000_000, recorded_at: Time.current }
    ])

    get root_path
    assert_response :success
    # The seeded sample's CPU renders in a usage cell.
    assert_select ".crow__cell--usage .usage__cpu", text: /42%/
  end

  test "Usage column shows the empty marker when a running container has no sample" do
    sign_in
    # No samples seeded at all → every running container's usage cell is "—".
    get root_path
    assert_response :success
    assert_select ".crow__cell--usage .usage--empty", text: "—"
    assert_select ".crow__cell--usage .usage__cpu", count: 0
  end

  test "resources JSON returns the documented shape for running containers" do
    sign_in
    now = Time.current
    MetricSample.insert_all([
      { service: "blog", role: "web", container_id: "blog-web-1", short_name: "blog-web-1",
        cpu_pct: 12.0, mem_bytes: 100_000_000, mem_limit: 1_000_000_000, recorded_at: now },
      { service: "api", role: "web", container_id: "api-web-1", short_name: "api-web-1",
        cpu_pct: 80.0, mem_bytes: 500_000_000, mem_limit: 1_000_000_000, recorded_at: now },
      # Stale (10m old) → must be excluded as "not running".
      { service: "old", role: "web", container_id: "old-1", short_name: "old-1",
        cpu_pct: 99.0, mem_bytes: 9, mem_limit: 1_000_000_000, recorded_at: now - 10.minutes }
    ])

    get resources_path
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal %w[containers total truncated].sort, body.keys.sort
    assert_equal 2, body["total"]
    assert_equal false, body["truncated"]

    ids = body["containers"].map { |c| c["id"] }
    assert_equal %w[api-web-1 blog-web-1], ids.sort
    assert_not_includes ids, "old-1"

    api = body["containers"].find { |c| c["id"] == "api-web-1" }
    assert_equal %w[id label service cpu mem].sort, api.keys.sort
    assert_equal "api-web-1", api["label"]
    assert_equal "api", api["service"]
    assert_equal 80.0, api["cpu"]
    assert_equal 500_000_000, api["mem"]
  end

  test "resources JSON caps at 25 and flags truncated" do
    sign_in
    now = Time.current
    rows = (1..30).map do |i|
      { service: "blog", role: "web", container_id: "c#{i}", short_name: "c#{i}",
        cpu_pct: i.to_f, mem_bytes: i * 1_000, mem_limit: 1_000_000, recorded_at: now }
    end
    MetricSample.insert_all(rows)

    get resources_path
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal 30, body["total"]
    assert_equal 25, body["containers"].size
    assert_equal true, body["truncated"]
  end

  test "resources endpoint requires authentication" do
    get resources_path
    assert_redirected_to new_session_path
  end

  test "dashboard renders the Resource usage section outside the dashboard frame" do
    sign_in
    get root_path
    assert_response :success

    # The resource-chart controller is mounted with the resources URL + the
    # CPU/Memory toggle and canvas.
    assert_select "[data-controller=resource-chart][data-resource-chart-url-value=?]", resources_path
    assert_select "canvas[data-resource-chart-target=canvas]"
    assert_select "button[data-resource-chart-metric-param=cpu]"
    assert_select "button[data-resource-chart-metric-param=mem]"

    # It must sit OUTSIDE the #dashboard auto-refresh frame, so the 5s frame
    # reload never tears the chart down. The chart now lives below the frame
    # (after it closes) — analysis, not the at-a-glance headline — so assert the
    # real invariant: the chart is not nested between the frame's open and close.
    frame_open  = response.body.index('<turbo-frame id="dashboard"')
    frame_close = response.body.index("</turbo-frame>", frame_open)
    chart_at    = response.body.index('data-controller="resource-chart"')
    assert frame_open && frame_close && chart_at
    nested = chart_at > frame_open && chart_at < frame_close
    assert_not nested, "resource chart must render outside the dashboard auto-refresh frame"
  end
end
