# frozen_string_literal: true

require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  # Regression: Time.zone.parse returns nil (not a raise) for blank/unparseable
  # input, so request_time must guard it — a bad proxy-log timestamp shouldn't
  # 500 the Requests page.
  test "request_time never raises on blank/nil/garbage timestamps" do
    assert_equal "", request_time(nil)
    assert_equal "", request_time("")
    assert_equal "not-a-date", request_time("not-a-date")
    assert_nothing_raised { request_time("2026-13-99") } # valid format, out of range
  end

  test "request_time formats a valid ISO timestamp as HH:MM:SS" do
    assert_match(/\A\d{2}:\d{2}:\d{2}\z/, request_time("2026-06-18T09:10:11Z"))
  end

  test "status_tone maps HTTP status classes to pill tones" do
    assert_equal "running", status_tone(204)
    assert_equal "off",     status_tone(301)
    assert_equal "warning", status_tone(404)
    assert_equal "error",   status_tone(503)
    assert_equal "neutral", status_tone(nil)
  end

  test "request_duration humanizes milliseconds" do
    assert_equal "12 ms",   request_duration(12.4)
    assert_equal "1.48 s",  request_duration(1480)
    assert_equal "0 ms",    request_duration(nil)
  end
end
