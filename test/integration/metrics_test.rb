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
end
