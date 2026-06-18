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
    assert_equal %w[blog], c.container_services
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

  # tail: "all" (the "All" selector) must not crash parse_log_stream's .last(tail).
  test "logs with tail: 'all' returns every line (no Array#last(String) crash)" do
    c = client
    raw = "2026-06-18T10:00:00Z one\n2026-06-18T10:00:01Z two\n2026-06-18T10:00:02Z three\n"
    c.define_singleton_method(:get_raw) { |_path, _query = {}| raw }

    all = c.logs("blog-web-1", tail: "all")
    assert_equal 3, all.size
    assert_equal "one", all.first[:message]
    # An integer tail still slices to the last N.
    assert_equal %w[two three], c.logs("blog-web-1", tail: 2).map { |l| l[:message] }
  end

  test "stats parses cpu%, mem bytes and mem% from the engine document" do
    c = client
    body = file_fixture("container_stats.json").read
    c.define_singleton_method(:stats_request) { |_path, _query = {}| body }

    stats = c.stats("blog-web-1")
    assert_equal 20.0, stats[:cpu_pct]
    assert_equal 100_000_000, stats[:mem_bytes]
    assert_equal 2_147_483_648, stats[:mem_limit]
    assert_in_delta 4.66, stats[:mem_pct], 0.01
  end

  test "stats cpu guard: nil when there is no prior (precpu) reading" do
    c = client
    doc = JSON.parse(file_fixture("container_stats.json").read)
    doc["precpu_stats"]["system_cpu_usage"] = 0
    c.define_singleton_method(:stats_request) { |_path, _query = {}| JSON.generate(doc) }

    stats = c.stats("blog-web-1")
    assert_nil stats[:cpu_pct], "no bogus cpu% on the first sample"
    # Memory is still computed even when cpu% is unavailable.
    assert_equal 100_000_000, stats[:mem_bytes]
  end

  test "stats returns nil (never raises) when the engine is unreachable" do
    c = client
    c.define_singleton_method(:stats_request) { |_path, _query = {}| raise DockerClient::Error, "unreachable" }
    assert_nil c.stats("blog-web-1")
  end
end
