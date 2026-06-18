# frozen_string_literal: true

require "test_helper"

# Covers Topology.build_apps — the shared grouping that turns the raw Docker
# container list (which includes every retained old version + proxy leftovers)
# into the current deployment view. Built from real-world shapes seen on a live
# host: multiple retained versions, "_replaced_" drained leftovers, and a
# fully-down service.
class TopologyTest < ActiveSupport::TestCase
  def container(id, status:, role: "web", service: "blog", started_at: Time.current, short_name: nil)
    Topology::Container.new(
      id: id, status: status, role: role, service: service, kind: "app",
      destination: "production", started_at: started_at,
      short_name: short_name || id, version: id, image: "img:#{id}"
    )
  end

  test "keeps only running replicas as current, retains the rest" do
    containers = [
      container("blog-web-new1", status: "running", started_at: 1.hour.ago),
      container("blog-web-new2", status: "running", started_at: 1.hour.ago),
      container("blog-web-old",  status: "exited",  started_at: 2.days.ago)
    ]

    web = Topology.build_apps(containers).first.roles.first
    assert_equal 2, web.containers.size
    assert web.containers.all?(&:running?)
    assert_equal 1, web.stale_count
    assert_not web.down?
  end

  test "filters out kamal-proxy _replaced_ leftovers entirely" do
    containers = [
      container("blog-web-live", status: "running"),
      container("blog-web-drain", status: "exited",
                short_name: "blog-web-a1b2c3d_replaced_deadbeef")
    ]

    web = Topology.build_apps(containers).first.roles.first
    assert_equal 1, web.containers.size
    assert_equal 0, web.stale_count, "replaced leftovers must not count as retained"
    assert_equal "blog-web-live", web.containers.first.id
  end

  test "a service with no running container is down with one representative" do
    containers = [
      container("worker-web-a", status: "exited", service: "worker", started_at: 5.hours.ago),
      container("worker-web-b", status: "exited", service: "worker", started_at: 2.hours.ago)
    ]

    role = Topology.build_apps(containers).first.roles.first
    assert role.down?
    assert_equal 0, role.running_count
    assert_equal 1, role.containers.size, "down role keeps one representative"
    assert_equal "worker-web-b", role.containers.first.id, "the most recent one"
    assert_equal 1, role.stale_count
  end

  test "groups by service then role, sorted by service name" do
    containers = [
      container("z", status: "running", service: "zebra"),
      container("a", status: "running", service: "apple", role: "job"),
      container("a2", status: "running", service: "apple", role: "web")
    ]

    apps = Topology.build_apps(containers)
    assert_equal %w[apple zebra], apps.map(&:service)
    assert_equal %w[job web], apps.first.roles.map(&:name)
  end

  test "image_repo strips the tag/digest but keeps a registry host:port" do
    repo = ->(image) { Topology::Container.new(image: image).image_repo }
    assert_equal "ghcr.io/me/app",            repo.("ghcr.io/me/app:80e79df0af210")
    assert_equal "localhost:5555/me/app",     repo.("localhost:5555/me/app:18bc6915f1")
    assert_equal "ghcr.io/me/app",            repo.("ghcr.io/me/app@sha256:deadbeef")
    assert_equal "mysql",                     repo.("mysql:8.4")
    assert_equal "",                          repo.(nil)
  end

  test "orphaned_route?: a route whose service has a container is NOT orphaned" do
    domain = Topology::Domain.new(host: "blog.acme.com", service: "blog")
    assert_not Topology.orphaned_route?(domain, %w[blog worker]),
      "a container carrying the route's exact service backs the route"
  end

  test "orphaned_route?: a service present (any status) backs the route" do
    domain = Topology::Domain.new(host: "blog.acme.com", service: "blog")
    # container_services lists every container's service, incl. exited ones — so
    # the mere presence of the label, regardless of status, means not orphaned.
    assert_not Topology.orphaned_route?(domain, %w[blog])
  end

  test "orphaned_route?: a blank-service route is never orphaned (not removable)" do
    domain = Topology::Domain.new(host: "x.example.com", service: nil)
    assert_not Topology.orphaned_route?(domain, %w[blog])
    assert_not Topology.orphaned_route?(domain, [])
  end

  test "orphaned_route?: a route whose service has no container IS orphaned" do
    domain = Topology::Domain.new(host: "pixelglass.app", service: "pixelglass-web")
    assert Topology.orphaned_route?(domain, %w[blog api])
  end

  test "orphaned_route?: a live sibling service does NOT mask an orphaned route" do
    # Regression: "manyrankapp" is orphaned, but a still-deployed
    # "manyrankapp-staging" used to keep it from being removable because their
    # container names share the "manyrankapp-" prefix. Exact-label matching fixes
    # that — the orphaned route is removable, the live sibling stays backed.
    orphaned = Topology::Domain.new(host: "manyrankapp.com", service: "manyrankapp")
    assert Topology.orphaned_route?(orphaned, %w[manyrankapp-staging api]),
      "a live sibling service must not mask an orphaned route"

    staging = Topology::Domain.new(host: "staging.manyrankapp.com", service: "manyrankapp-staging")
    assert_not Topology.orphaned_route?(staging, %w[manyrankapp-staging api])
  end

  test "ignores accessory and proxy containers" do
    containers = [
      container("blog-web-1", status: "running"),
      Topology::Container.new(id: "db", kind: "accessory", service: "blog-mysql", status: "running"),
      Topology::Container.new(id: "kamal-proxy", kind: "proxy", status: "running")
    ]

    apps = Topology.build_apps(containers)
    assert_equal 1, apps.size
    assert_equal "blog", apps.first.service
  end
end
