# frozen_string_literal: true

require "test_helper"

class ProxyRequestsTest < ActionDispatch::IntegrationTest
  test "redirects to login when signed out" do
    get proxy_requests_path
    assert_redirected_to new_session_path
  end

  test "renders the request table with status pills when signed in" do
    sign_in
    get proxy_requests_path
    assert_response :success

    assert_select "h1", text: "Requests"

    # Auto-refresh frame (the shared refresh controller), breaking links to _top.
    assert_select "turbo-frame#proxy-requests[target=?][data-controller=?]", "_top", "refresh"

    # Columns present.
    assert_select "table.requests thead th", text: "Status"
    assert_select "table.requests thead th", text: "Duration"

    # Status pills carry the tone data-attribute (green 2xx, warn 4xx, error 5xx).
    assert_select "td .pill[data-status=?]", "running"   # a 2xx
    assert_select "td .pill[data-status=?]", "warning"   # a 4xx
    assert_select "td .pill[data-status=?]", "error"     # a 5xx
  end

  test "the Requests nav item is active on this page" do
    sign_in
    get proxy_requests_path
    assert_response :success
    assert_select "a.nav-item[href=?][aria-current=?]", proxy_requests_path, "page", text: "Requests"
  end

  test "shows kamal-proxy-not-found empty state when no proxy" do
    sign_in
    # Drop the proxy container so docker.proxy is nil.
    DockerClient::Fake.new.remove!("kamal-proxy")

    get proxy_requests_path
    assert_response :success
    assert_select ".empty__title", text: /kamal-proxy not found/
    assert_select "turbo-frame#proxy-requests", count: 0
  end
end
