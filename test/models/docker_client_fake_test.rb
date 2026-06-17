# frozen_string_literal: true

require "test_helper"

# Covers the destructive mutations on the Fake backend: container removal and
# orphaned-route removal both mutate the in-memory store so the UI/tests observe
# the change, plus container_names for orphan detection.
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
    assert Topology.orphaned_route?(domain, @docker.container_names)
  end

  test "the blog route is NOT orphaned (containers back it)" do
    domain = @docker.domains.find { |d| d.service == "blog" }
    assert_not Topology.orphaned_route?(domain, @docker.container_names)
  end

  test "container_names includes exited/retained containers" do
    names = @docker.container_names
    assert_includes names, "blog-web-0ld9c0d", "retained (exited) container listed"
    assert_includes names, "worker-web-77a1f02", "down service's containers listed"
  end
end
