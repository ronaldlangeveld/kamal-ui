# frozen_string_literal: true

require "test_helper"

# The Local backend must tolerate a container vanishing between the container
# *listing* and the per-container inspect/logs/env. That happens routinely right
# after a removal (the listing is a snapshot) and on the 5s dashboard refresh —
# it must degrade, not 500. These tests stub the HTTP layer to force a 404.
class DockerClientLocalTest < ActiveSupport::TestCase
  def client
    DockerClient::Local.new(host: "http://docker.invalid")
  end

  test "inspect_all skips a container removed mid-request instead of raising" do
    c = client
    c.define_singleton_method(:get) do |path, _query = {}|
      case path
      when "/containers/json"
        [ { "Id" => "live" }, { "Id" => "removed" } ]
      when "/containers/live/json"
        { "Id" => "live", "Name" => "/blog-web-abc1234",
          "State" => { "Status" => "running" },
          "Config" => { "Labels" => { "service" => "blog", "role" => "web" } } }
      else # /containers/removed/json — gone between list and inspect
        raise DockerClient::Error, "docker API GET #{path} → 404"
      end
    end

    assert_equal [ "blog-web-abc1234" ], c.container_names
    assert_equal %w[blog], c.apps.map(&:service)
  end

  test "env returns [] when the container is gone" do
    c = client
    c.define_singleton_method(:inspect) { |_id| raise DockerClient::Error, "404" }
    assert_equal [], c.env("gone")
  end

  test "logs returns [] when the container is gone" do
    c = client
    c.define_singleton_method(:get_raw) { |_path, _query = {}| raise DockerClient::Error, "404" }
    assert_equal [], c.logs("gone")
  end
end
