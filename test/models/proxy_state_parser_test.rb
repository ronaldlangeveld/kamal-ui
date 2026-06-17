# frozen_string_literal: true

require "test_helper"

class ProxyStateParserTest < ActiveSupport::TestCase
  setup do
    @domains = ProxyStateParser.parse_file(file_fixture("kamal-proxy.state").to_s)
  end

  test "expands one Domain per host" do
    blog_hosts = @domains.select { |d| d.service == "blog" }.map(&:host)
    assert_equal %w[blog.acme.com www.acme.com], blog_hosts.sort
  end

  test "letsencrypt when tls_enabled with acme_directory" do
    blog = @domains.find { |d| d.service == "blog" }
    assert_equal "letsencrypt", blog.tls
  end

  test "custom when tls_enabled with a cert path" do
    api = @domains.find { |d| d.service == "api" }
    assert_equal "custom", api.tls
  end

  test "off when tls disabled" do
    status = @domains.find { |d| d.service == "status" }
    assert_equal "off", status.tls
  end

  test "empty hosts become a wildcard" do
    status = @domains.find { |d| d.service == "status" }
    assert_equal "*", status.host
  end

  test "maps pause_controller.state to running/paused/stopped" do
    assert_equal "active", @domains.find { |d| d.service == "blog" }.state
    assert_equal "paused", @domains.find { |d| d.service == "api" }.state
    assert_equal "stopped", @domains.find { |d| d.service == "status" }.state
  end

  test "reads path prefixes and active targets" do
    api = @domains.find { |d| d.service == "api" }
    assert_equal "/v1", api.path_prefix
    assert_equal "10.0.0.5:4000", api.target
  end

  test "reads the service from the array 'name' field (real kamal-proxy format)" do
    assert_equal %w[api blog status], @domains.map(&:service).uniq.sort
  end

  test "an entry with no name yields a blank service, not a crash" do
    domains = ProxyStateParser.parse('[{"options":{"hosts":["x.example.com"]}}]')
    assert_equal "x.example.com", domains.first.host
    assert domains.first.service.blank?
  end

  test "missing file degrades to empty" do
    assert_equal [], ProxyStateParser.parse_file("/nope/missing.state")
  end

  test "invalid json degrades to empty" do
    assert_equal [], ProxyStateParser.parse("not json{")
  end
end
