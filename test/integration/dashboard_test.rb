# frozen_string_literal: true

require "test_helper"

class DashboardTest < ActionDispatch::IntegrationTest
  test "redirects to login when signed out" do
    get root_path
    assert_redirected_to new_session_path
  end

  test "renders apps, accessories and proxy when signed in" do
    sign_in
    get root_path
    assert_response :success
    assert_select "h1", text: "Your fleet"
    assert_select ".page-head__eyebrow", text: "Overview"
    assert_select ".service__name", text: "blog"
    assert_select ".service__name", text: "api"
    assert_match "blog-mysql", response.body
    assert_match "kamal-proxy", response.body

    # The auto-refresh frame must let links break out to the top page, else
    # "Open" navigates the frame → "Content missing".
    assert_select "turbo-frame#dashboard[target=?]", "_top"
    assert_select "a[href=?]", app_path("blog")
  end

  test "dashboard shows current state: retained collapsed, down service surfaced" do
    sign_in
    # The Usage column now reads the latest persisted sample (not a live Docker
    # call), so seed one for a running container.
    MetricSample.insert_all([
      { service: "blog", role: "web", container_id: "blog-web-1", short_name: "blog-web-1",
        cpu_pct: 37.0, mem_bytes: 120_000_000, mem_limit: 1_000_000_000, recorded_at: Time.current }
    ])
    get root_path
    assert_response :success

    # Retained old versions collapse into a count, not dead rows.
    assert_select ".role__badge", text: /\A2 replicas\z/   # blog web: 2 running
    assert_match(/\+1 older/, response.body)                # 1 retained version

    # A fully-down service is surfaced, and drives the Attention hero banner.
    assert_select ".service__name", text: "worker"
    assert_select ".role__badge", text: "down"
    assert_select ".hero[data-status=?] .hero__label", "stopped", text: "Attention"

    # Stat labels reflect running/health, not Docker healthchecks.
    assert_select ".stat__label", text: /Running/
    assert_select ".stat__label", text: /Health/

    # Per-container resource usage: a Usage header and at least one cell with a
    # CPU% reading for a running container.
    assert_select ".crow__head .crow__cell--usage", text: "Usage"
    assert_select ".crow__cell--usage .usage__cpu", text: /%/
  end

  test "app detail shows containers, masked env, and logs" do
    sign_in
    get app_path("blog")
    assert_response :success
    assert_select "h1", text: "blog"
    assert_select ".dl dt", text: "DATABASE_URL"
    assert_select ".secret" # secret value masked
    assert_select ".logs"
    # Live state is wrapped in an auto-refreshing frame that breaks links out to _top.
    assert_select "turbo-frame#app-state[target=?][data-controller=?]", "_top", "refresh"
  end

  test "app detail surfaces retained containers with a Remove action and prune" do
    sign_in
    get app_path("blog")
    assert_response :success

    # The retained old version (hidden behind "+N older" on the dashboard) is
    # listed here with a removal form and flagged retained.
    assert_match "blog-web-0ld9c0d", response.body
    assert_select "tr.row--retained .badge", text: "retained"
    assert_select "form[action=?]", container_action_path("blog-web-old", container_action: "remove")

    # And the role offers a bulk Prune action for its non-running retained set.
    assert_select "form[action=?]", prune_app_path("blog", role: "web")
  end

  test "domains page lists routed hosts" do
    sign_in
    get domains_path
    assert_response :success
    assert_match "blog.acme.com", response.body
  end

  test "unknown service redirects home" do
    sign_in
    get app_path("nope")
    assert_redirected_to root_path
  end

  test "login then logout" do
    sign_in
    assert_redirected_to root_path
    delete session_path
    assert_redirected_to new_session_path
    get root_path
    assert_redirected_to new_session_path
  end

  test "wrong password is rejected" do
    post session_path, params: { email_address: admin.email_address, password: "nope" }
    assert_response :unprocessable_entity
  end
end
