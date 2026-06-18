# frozen_string_literal: true

require "test_helper"

# The polled log tail endpoint (#logs) and the log panel chrome on the app
# detail page: configurable tail with an "All" escape hatch and a MAX_TAIL clamp.
class LogsTest < ActionDispatch::IntegrationTest
  def turbo_headers
    { "Accept" => "text/vnd.turbo-stream.html" }
  end

  test "logs endpoint passes an explicit tail through to the backend" do
    sign_in
    captured = capture_tail { get_logs(tail: 1000) }
    assert_response :success
    assert_equal 1000, captured
  end

  test "logs endpoint passes the literal 'all' through (Docker's everything escape hatch)" do
    sign_in
    captured = capture_tail { get_logs(tail: "all") }
    assert_response :success
    assert_equal "all", captured
  end

  test "logs endpoint clamps an oversized tail to MAX_TAIL" do
    sign_in
    captured = capture_tail { get_logs(tail: 999_999) }
    assert_response :success
    assert_equal AppsController::MAX_TAIL, captured
  end

  test "logs endpoint defaults to DEFAULT_TAIL when tail is blank or invalid" do
    sign_in
    assert_equal AppsController::DEFAULT_TAIL, capture_tail { get_logs }
    assert_equal AppsController::DEFAULT_TAIL, capture_tail { get_logs(tail: "") }
    assert_equal AppsController::DEFAULT_TAIL, capture_tail { get_logs(tail: "notanumber") }
  end

  test "app detail renders the tail selector and filter input in the log panel" do
    sign_in
    get app_path("blog")
    assert_response :success
    # Segmented tail selector incl. the "All" escape hatch.
    assert_select ".logs__tail-btn[data-logs-tail-param=all]", text: "All"
    assert_select ".logs__tail-btn[data-logs-tail-param='200'].is-active"
    # Real, wired filter input (replaces the old dead button).
    assert_select "input.logs__filter[data-logs-target=filter]"
    # Follow toggle + tail value are wired on the controller mount.
    assert_select "[data-controller=logs][data-logs-following-value=true][data-logs-tail-value='200']"
  end

  private

  def get_logs(tail: :__unset)
    params = { container: "blog-web-1" }
    params[:tail] = tail unless tail == :__unset
    get logs_app_path("blog", format: :turbo_stream, **params), headers: turbo_headers
  end

  # The controller builds a fresh Fake per request, so stub #logs on the Fake
  # class to record the tail any instance is asked for, then restore it.
  def capture_tail
    captured = nil
    original = DockerClient::Fake.instance_method(:logs)
    DockerClient::Fake.define_method(:logs) do |container, tail: 200, since: nil|
      captured = tail
      []
    end
    yield
    captured
  ensure
    DockerClient::Fake.define_method(:logs, original)
  end
end
