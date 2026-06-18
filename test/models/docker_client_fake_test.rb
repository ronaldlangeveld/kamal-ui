# frozen_string_literal: true

require "test_helper"

# Covers the destructive mutations on the Fake backend: container removal and
# orphaned-route removal both mutate the in-memory store so the UI/tests observe
# the change, plus container_services for orphan detection.
class DockerClientFakeTest < ActiveSupport::TestCase
  setup { @docker = DockerClient::Fake.new }

  test "remove! drops the container from apps and lists" do
    assert @docker.container("blog-web-old"), "fixture present before remove"

    assert @docker.remove!(@docker.container("blog-web-old"))

    assert_nil @docker.container("blog-web-old")
    names = @docker.apps.flat_map(&:containers).map(&:id)
    assert_not_includes names, "blog-web-old"
    assert_not_includes @docker.container_names, "blog-web-0ld9c0d"
  end

  test "remove! accepts a bare id and raises on unknown" do
    assert @docker.remove!("worker-web-1")
    assert_nil @docker.container("worker-web-1")
    assert_raises(DockerClient::Error) { @docker.remove!("ghost") }
  end

  test "remove_route! removes every domain for that service" do
    assert @docker.domains.any? { |d| d.service == "pixelglass-web" }

    assert @docker.remove_route!("pixelglass-web")

    assert_empty @docker.domains.select { |d| d.service == "pixelglass-web" }
    # Other services' routes are untouched.
    assert @docker.domains.any? { |d| d.service == "blog" }
  end

  test "the pixelglass-web route is orphaned (no backing container)" do
    domain = @docker.domains.find { |d| d.service == "pixelglass-web" }
    assert domain, "orphaned-route fixture present"
    assert Topology.orphaned_route?(domain, @docker.container_services)
  end

  test "the blog route is NOT orphaned (containers back it)" do
    domain = @docker.domains.find { |d| d.service == "blog" }
    assert_not Topology.orphaned_route?(domain, @docker.container_services)
  end

  test "container_names includes exited/retained containers" do
    names = @docker.container_names
    assert_includes names, "blog-web-0ld9c0d", "retained (exited) container listed"
    assert_includes names, "worker-web-77a1f02", "down service's containers listed"
  end

  test "container_services lists the service label of every container" do
    services = @docker.container_services
    # The down "worker" service still has containers, so it must appear — that's
    # what keeps a still-deployed-but-stopped service's route from looking orphaned.
    assert_includes services, "worker"
    assert_includes services, "blog"
    # No container backs pixelglass-web, so its label is absent (route is orphaned).
    assert_not_includes services, "pixelglass-web"
  end

  test "stats returns numeric cpu/mem for a running container" do
    stats = @docker.stats("blog-web-1")
    assert_kind_of Numeric, stats[:cpu_pct]
    assert_kind_of Numeric, stats[:mem_bytes]
    assert_kind_of Numeric, stats[:mem_limit]
    assert_operator stats[:mem_bytes], :<=, stats[:mem_limit]
    assert_in_delta stats[:mem_bytes].to_f / stats[:mem_limit] * 100, stats[:mem_pct], 0.01
  end

  test "stats is stable across calls (seeded off the id)" do
    assert_equal @docker.stats("blog-web-1"), @docker.stats("blog-web-1")
  end

  test "stats returns nil for an exited container" do
    assert_nil @docker.stats("worker-web-1")
  end

  test "proxy_request_log returns newest-first records with the documented shape" do
    log = @docker.proxy_request_log(tail: 200)
    assert log.any?, "fake synthesizes request records"

    req = log.first
    %i[time method host path status duration_ms service target remote_addr scheme].each do |key|
      assert req.key?(key), "request hash has #{key}"
    end
    assert_kind_of Integer, req[:status]
    assert_kind_of Numeric, req[:duration_ms]

    # Newest first: timestamps are non-increasing.
    times = log.map { |r| Time.zone.parse(r[:time]) }
    assert_equal times, times.sort.reverse
  end

  test "proxy_request_log includes at least one 4xx and one 5xx (for color-coding)" do
    statuses = @docker.proxy_request_log(tail: 200).map { |r| r[:status] }
    assert statuses.any? { |s| (400..499).cover?(s) }, "has a 4xx"
    assert statuses.any? { |s| (500..599).cover?(s) }, "has a 5xx"
  end

  test "proxy_request_log respects a smaller tail" do
    assert_equal 5, @docker.proxy_request_log(tail: 5).size
  end

  test "stats_for covers only running containers" do
    containers = @docker.apps.flat_map(&:containers)
    running    = containers.select(&:running?)
    stopped    = containers.reject(&:running?)

    map = @docker.stats_for(containers)
    running.each { |c| assert map[c.id], "running #{c.id} has stats" }
    stopped.each { |c| assert_not map.key?(c.id), "stopped #{c.id} not queried" }
  end
end
