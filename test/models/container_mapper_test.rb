# frozen_string_literal: true

require "test_helper"

class ContainerMapperTest < ActiveSupport::TestCase
  setup do
    json = file_fixture("containers_inspect.json").read
    @mapper = ContainerMapper.new(JSON.parse(json))
  end

  test "groups app containers into services and roles" do
    apps = @mapper.apps.sort_by(&:service)
    assert_equal %w[api blog], apps.map(&:service)

    blog = apps.find { |a| a.service == "blog" }
    assert_equal "production", blog.destination
    assert_equal %w[job web], blog.roles.map(&:name).sort
    web = blog.roles.find { |r| r.name == "web" }
    # Two running web are the current replicas; the exited old version is retained
    # (counted, not listed) so the dashboard isn't cluttered with dead rows.
    assert_equal 2, web.containers.size
    assert web.containers.all?(&:running?)
    assert_equal 1, web.stale_count
    assert_not web.down?
  end

  test "parses version from KAMAL_VERSION env, truncated downstream" do
    blog = @mapper.apps.find { |a| a.service == "blog" }
    versions = blog.roles.flat_map(&:containers).map(&:version)
    assert_includes versions, "a1b2c3d"
  end

  test "detects kind: proxy, app, accessory" do
    kinds = @mapper.containers.group_by(&:kind).transform_values(&:size)
    assert_equal 1, kinds["proxy"]
    assert_equal 1, kinds["accessory"]
    assert_operator kinds["app"], :>=, 4
  end

  test "accessory display name is the service label and parent is derived" do
    acc = @mapper.accessories.first
    assert_equal "blog-mysql", acc.name
    assert_equal "blog", acc.service
    assert_equal "accessory", acc.container.kind
  end

  test "proxy container is identified by name" do
    proxy = @mapper.proxy
    assert_equal "kamal-proxy", proxy.short_name
    assert_equal "proxy", proxy.kind
    assert_includes proxy.ports, "443→443"
    assert_includes proxy.ports, "80→80"
  end

  test "maps status, health, and ports" do
    container = @mapper.containers.find { |c| c.short_name == "blog-web-production-a1b2c3d" }
    assert_equal "running", container.status
    assert_equal "healthy", container.health
    assert_includes container.ports, "80→3000"
  end

  test "health defaults to none and uptime is dash for exited containers" do
    exited = @mapper.containers.find { |c| c.status == "exited" }
    assert_equal "none", exited.health
    assert_equal "—", exited.uptime
  end

  test "uptime is humanized for running containers" do
    container = @mapper.containers.find { |c| c.short_name == "blog-web-production-a1b2c3d" }
    assert_match(/\d+d/, container.uptime)
  end
end
