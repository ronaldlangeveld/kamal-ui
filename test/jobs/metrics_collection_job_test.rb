# frozen_string_literal: true

require "test_helper"

class MetricsCollectionJobTest < ActiveJob::TestCase
  test "inserts one row per running app container, sharing a recorded_at" do
    docker  = DockerClient::Fake.new
    running = docker.apps.flat_map { |a| a.roles.flat_map(&:containers) }.select(&:running?)
    assert running.any?, "fixture has running containers"

    assert_difference -> { MetricSample.count }, running.size do
      MetricsCollectionJob.perform_now
    end

    rows = MetricSample.all.to_a
    # Every running app container is represented, with its service/role carried.
    assert_equal running.map(&:id).sort, rows.map(&:container_id).sort
    blog_web = rows.find { |r| r.container_id == "blog-web-1" }
    assert_equal "blog", blog_web.service
    assert_equal "web", blog_web.role
    assert_kind_of Numeric, blog_web.cpu_pct
    assert_operator blog_web.mem_bytes, :>, 0

    # All rows in one run share a single tick timestamp (exact per-tick aggregation).
    assert_equal 1, rows.map(&:recorded_at).uniq.size
  end

  test "does not insert rows for stopped containers" do
    MetricsCollectionJob.perform_now
    # The down "worker" service and retained/exited containers must not appear.
    assert_empty MetricSample.where(service: "worker")
    assert_not MetricSample.exists?(container_id: "blog-web-old")
  end

  test "prunes rows older than the 30-day retention window" do
    MetricSample.insert_all([
      { service: "blog", role: "web", container_id: "ancient", short_name: "ancient",
        cpu_pct: 1.0, mem_bytes: 1, mem_limit: 1000, recorded_at: 40.days.ago }
    ])

    MetricsCollectionJob.perform_now

    assert_not MetricSample.exists?(container_id: "ancient"), "old row pruned"
    assert MetricSample.where("recorded_at > ?", 1.hour.ago).any?, "fresh rows written"
  end

  test "never raises when Docker is unavailable" do
    raising = Object.new.tap do |o|
      def o.apps = raise(DockerClient::Error, "down")
    end

    original = DockerClient.method(:build)
    DockerClient.define_singleton_method(:build) { raising }
    assert_nothing_raised { MetricsCollectionJob.perform_now }
  ensure
    DockerClient.define_singleton_method(:build, original)
  end
end
