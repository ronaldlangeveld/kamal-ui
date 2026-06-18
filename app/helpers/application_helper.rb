# frozen_string_literal: true

module ApplicationHelper
  # Map an HTTP status code to a pill `data-status` tone:
  #   2xx → running (green) · 3xx → off/neutral · 4xx → warning · 5xx → error
  def status_tone(status)
    case status.to_i
    when 200..299 then "running"
    when 300..399 then "off"
    when 400..499 then "warning"
    when 500..599 then "error"
    else "neutral"
    end
  end

  # Humanize a duration in milliseconds: "%d ms" under 1000, else "%.2f s".
  def request_duration(ms)
    ms = ms.to_f
    ms < 1000 ? format("%d ms", ms.round) : format("%.2f s", ms / 1000.0)
  end

  # Format an ISO-8601 request timestamp to HH:MM:SS (local zone). Falls back to
  # the raw string when blank/unparseable — Time.zone.parse returns nil (not a
  # raise) for those, so guard it; never blow up a row over a bad timestamp.
  def request_time(iso)
    parsed = Time.zone.parse(iso.to_s)
    parsed ? parsed.strftime("%H:%M:%S") : iso.to_s
  rescue ArgumentError, TypeError
    iso.to_s
  end
end
