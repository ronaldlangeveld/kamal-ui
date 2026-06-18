# frozen_string_literal: true

require "test_helper"

class ProxyRequestParserTest < ActiveSupport::TestCase
  REQUEST_LINE = {
    "time" => "2026-06-18T09:10:11.123Z", "level" => "INFO", "msg" => "Request",
    "host" => "blog.acme.com", "port" => 443, "path" => "/articles",
    "request_id" => "abc", "status" => 200, "service" => "blog-web",
    "target" => "10.0.0.4:3000", "duration" => 12_534_000, "method" => "GET",
    "resp_content_length" => 3128, "remote_addr" => "1.2.3.4",
    "user_agent" => "curl", "scheme" => "https", "query" => "page=2"
  }.to_json

  test "parse extracts the documented fields from a Request line" do
    req = ProxyRequestParser.parse(REQUEST_LINE)

    assert_equal "2026-06-18T09:10:11.123Z", req[:time]
    assert_equal "GET", req[:method]
    assert_equal "blog.acme.com", req[:host]
    assert_equal "/articles", req[:path]
    assert_equal "page=2", req[:query]
    assert_equal 200, req[:status]
    assert_kind_of Integer, req[:status]
    assert_equal "blog-web", req[:service]
    assert_equal "10.0.0.4:3000", req[:target]
    assert_equal "1.2.3.4", req[:remote_addr]
    assert_equal "https", req[:scheme]
  end

  test "parse converts duration nanoseconds to milliseconds" do
    # 12_534_000 ns / 1_000_000 = 12.534 ms
    assert_in_delta 12.534, ProxyRequestParser.parse(REQUEST_LINE)[:duration_ms], 0.0001
  end

  test "parse returns nil for a non-Request JSON line" do
    assert_nil ProxyRequestParser.parse(%({"msg":"Started in 4ms","level":"INFO"}))
  end

  test "parse returns nil for a non-JSON line" do
    assert_nil ProxyRequestParser.parse("not json at all")
    assert_nil ProxyRequestParser.parse("")
  end

  test "parse_lines filter_maps over an array, dropping non-request and non-JSON lines" do
    lines = [ REQUEST_LINE, %({"msg":"Started"}), "garbage", REQUEST_LINE ]
    parsed = ProxyRequestParser.parse_lines(lines)

    assert_equal 2, parsed.size
    assert(parsed.all? { |r| r[:method] == "GET" })
  end
end
