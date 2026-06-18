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

  # A request is "slow" (worth color-weighting) at/above this duration in ms.
  SLOW_REQUEST_MS = 1000

  def slow_request?(ms)
    ms.to_f >= SLOW_REQUEST_MS
  end

  # Roll a list of parsed request hashes (see ProxyRequestParser) into the small
  # summary the Requests page shows above the log: a count per status class plus
  # total, average and slowest duration. Pure aggregation; safe on [] (zeros).
  #
  # @param requests [Array<Hash>] each with :status and :duration_ms
  # @return [Hash] { total:, by_class: {"2xx"=>n,…}, avg_ms:, max_ms:, error_rate: }
  def request_stats(requests)
    requests = Array(requests)
    by_class = Hash.new(0)
    durations = []

    requests.each do |req|
      by_class[status_class(req[:status])] += 1
      durations << req[:duration_ms].to_f if req[:duration_ms]
    end

    total = requests.size
    errors = by_class["4xx"] + by_class["5xx"]

    {
      total: total,
      by_class: by_class,
      avg_ms: durations.any? ? (durations.sum / durations.size) : 0.0,
      max_ms: durations.max || 0.0,
      error_rate: total.positive? ? (errors.to_f / total * 100) : 0.0
    }
  end

  # A friendly day label for grouping the activity feed: "Today" / "Yesterday"
  # for the two most recent days, otherwise a warm date like "Tue, Jun 17".
  def activity_day_label(time)
    today = Time.zone.today
    date = time.to_date
    case (today - date).to_i
    when 0 then "Today"
    when 1 then "Yesterday"
    else date.strftime("%a, %b %-d")
    end
  end

  # Bucket an HTTP status into its class label: "1xx"…"5xx" for any code in the
  # HTTP range, else "other" (nil / out-of-range). The Requests strip only reads
  # the 2xx–5xx keys; a stray 1xx falls through Hash.new(0) as 0.
  def status_class(status)
    code = status.to_i
    return "other" unless (100..599).cover?(code)

    "#{code / 100}xx"
  end

  # At-a-glance vitals for an app's hero strip: replicas up / total, current
  # aggregate CPU% and memory across its running containers (summed from the
  # latest persisted samples passed in as `stats`), and whether anything is down.
  #
  # @param app [Topology::App]
  # @param stats [Hash{String=>Hash}] id => { cpu_pct:, mem_bytes:, … }
  # @return [Hash] { running:, total:, down:, cpu_pct:, mem_bytes: }
  def app_vitals(app, stats)
    stats = stats || {}
    containers = app.containers
    running = containers.select(&:running?)

    samples = running.filter_map { |c| stats[c.id] }
    cpu = samples.sum { |s| s[:cpu_pct].to_f }
    mem = samples.sum { |s| s[:mem_bytes].to_i }

    {
      running: running.size,
      total: containers.size,
      down: app.roles.any?(&:down?),
      cpu_pct: samples.any? ? cpu : nil,
      mem_bytes: samples.any? ? mem : nil
    }
  end
end
