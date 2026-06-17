# frozen_string_literal: true

require "test_helper"

# Orphaned-route removal: the server-side gate (a live route can never be
# removed via a crafted request), the happy path, the audit job, and the
# Domains page render (Remove only on orphaned routes).
class ProxyRoutesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "requires authentication" do
    delete proxy_route_path("pixelglass-web")
    assert_redirected_to new_session_path
  end

  test "removing an ORPHANED route enqueues RemoveRouteJob" do
    sign_in
    assert_enqueued_with(job: RemoveRouteJob) do
      delete proxy_route_path("pixelglass-web")
    end
    assert_response :redirect
  end

  test "removing a NON-orphaned (live) route is rejected by the server gate" do
    sign_in
    # "blog" is backed by running containers — must be impossible to remove.
    assert_no_enqueued_jobs only: RemoveRouteJob do
      delete proxy_route_path("blog")
    end
    assert_redirected_to domains_path
    follow_redirect!
    assert_match(/still backed by containers/i, response.body)
  end

  test "non-orphaned rejection returns 422 on the turbo_stream format" do
    sign_in
    delete proxy_route_path("blog"), as: :turbo_stream
    assert_response :unprocessable_entity
  end

  test "unknown service is rejected" do
    sign_in
    assert_no_enqueued_jobs only: RemoveRouteJob do
      delete proxy_route_path("does-not-exist")
    end
    assert_redirected_to domains_path
  end

  test "the gate ignores a forged orphaned flag — re-checks server-side" do
    sign_in
    # Even with a hand-crafted param, a backed service stays unremovable.
    assert_no_enqueued_jobs only: RemoveRouteJob do
      delete proxy_route_path("blog"), params: { orphaned: "true" }
    end
  end

  test "RemoveRouteJob removes the route and writes a success ActionLog" do
    DockerClient::Fake.reset!
    assert_difference -> { ActionLog.count }, 1 do
      RemoveRouteJob.perform_now(
        service: "pixelglass-web", actor: "admin@kamal.test", target: "pixelglass.app"
      )
    end

    log = ActionLog.recent.first
    assert_equal "remove_route", log.action
    assert_equal "success", log.result
    assert_empty DockerClient.build.domains.select { |d| d.service == "pixelglass-web" }
  end

  test "Domains page shows a Remove action only for an orphaned route" do
    sign_in
    get domains_path
    assert_response :success

    # The orphaned route is flagged and gets a Remove route action…
    assert_select "td", text: /Orphaned/
    assert_select "form[action=?][method=?]", proxy_route_path("pixelglass-web"), "post" do
      assert_select "input[name=?][value=?]", "_method", "delete"
    end

    # …while a backed service (blog) gets no remove form.
    assert_select "form[action=?]", proxy_route_path("blog"), count: 0
  end
end
