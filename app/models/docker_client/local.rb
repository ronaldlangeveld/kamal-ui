# frozen_string_literal: true

require "net/http"
require "uri"
require "json"

class DockerClient
  # Talks plain HTTP to the Docker Engine API exposed over TCP by a
  # tecnativa/docker-socket-proxy. No unix-socket plumbing required.
  #
  #   DOCKER_HOST (default http://docker-proxy:2375)
  #   KAMAL_PROXY_STATE_PATH (default /kamal-proxy-config/kamal-proxy.state)
  class Local < DockerClient
    DEFAULT_HOST = "http://docker-proxy:2375"
    DEFAULT_STATE_PATH = "/kamal-proxy-config/kamal-proxy.state"

    def initialize(host: ENV.fetch("DOCKER_HOST", DEFAULT_HOST),
                   state_path: ENV.fetch("KAMAL_PROXY_STATE_PATH", DEFAULT_STATE_PATH))
      super()
      @base = URI.parse(host)
      @state_path = state_path
    end

    def apps        = mapper.apps
    def accessories = mapper.accessories
    def proxy       = mapper.proxy

    def domains
      ProxyStateParser.parse_file(@state_path)
    end

    def container(id)
      mapper_for([ inspect(id) ]).containers.first
    rescue Error
      nil
    end

    def env(id)
      doc = inspect(id)
      Array(doc&.dig("Config", "Env")).map do |pair|
        key, value = pair.to_s.split("=", 2)
        secret = sensitive?(key)
        { key: key, value: secret ? "secret" : value, secret: secret }
      end
    rescue Error
      [] # container gone (e.g. removed) — degrade instead of 500ing
    end

    def logs(container, tail: 200, since: nil)
      id = container.respond_to?(:id) ? container.id : container
      query = { stdout: 1, stderr: 1, timestamps: 1, tail: tail }
      query[:since] = since.to_i if since
      raw = get_raw("/containers/#{id}/logs", query)
      parse_log_stream(raw, tail)
    rescue Error
      [] # container gone (e.g. removed) — degrade instead of 500ing
    end

    # kamal-proxy logs one JSON object per request to stdout; we read them via
    # `docker logs`, parse, and return NEWEST FIRST. logs() returns chronological
    # and already rescues (returns [] when the container is gone), so this never
    # raises. Retention is bounded by the proxy container's log rotation.
    def proxy_request_log(tail: 200)
      container = proxy
      return [] unless container

      messages = logs(container, tail: tail).map { |l| l[:message] }
      ProxyRequestParser.parse_lines(messages).reverse
    end

    def start!(container)   = lifecycle(container, "start")
    def stop!(container)    = lifecycle(container, "stop")
    def restart!(container) = lifecycle(container, "restart")

    # DELETE /containers/{id}?force=1 — force so running containers can be
    # removed too. We never pass `v`, so volumes are left intact.
    def remove!(container)
      id = container.respond_to?(:id) ? container.id : container
      delete("/containers/#{id}", force: 1)
      true
    end

    # Runs `kamal-proxy remove <service>` inside the kamal-proxy container via the
    # Docker exec API (create exec → start → read exit code). The proxy can't
    # remove a route whose project is gone, so this is the manual escape hatch.
    def remove_route!(service)
      exec_id = create_exec([ "kamal-proxy", "remove", service.to_s ])
      start_exec(exec_id)
      exit_code = inspect_exec(exec_id)
      # A nil/missing ExitCode (still running, or no result) is treated as failure
      # — only an explicit 0 is success.
      raise Error, "kamal-proxy remove #{service} exited #{exit_code.inspect}" unless exit_code == 0

      true
    end

    # Every container's `service` label (incl. exited) — the signal for orphaned
    # routes (a route is orphaned when no container carries its exact service).
    def container_services
      mapper.containers.map(&:service)
    end

    # Every container short_name (incl. exited) — the full container inventory.
    def container_names
      mapper.containers.map(&:short_name)
    end

    def healthy?
      get("/_ping") || true
      true
    rescue Error
      false
    end

    # GET /containers/{id}/stats?stream=false → one snapshot. Parsed into a flat
    # usage hash. Uses a FRESH, short-lived connection per call (never the shared
    # @http) because stats_for fans this out across threads and @http isn't
    # concurrency-safe. Any failure (unreachable, parse, nil math) → nil.
    def stats(container_or_id)
      id  = container_or_id.respond_to?(:id) ? container_or_id.id : container_or_id
      raw = stats_request("/containers/#{id}/stats", stream: false)
      parse_stats(JSON.parse(raw))
    rescue StandardError
      nil
    end

    private

    STATS_READ_TIMEOUT = 4

    # A one-shot GET on its own connection (open/close), so concurrent stats
    # calls from stats_for never share @http. Returns the raw body.
    def stats_request(path, query = {})
      uri  = uri_for(path, query)
      conn = Net::HTTP.new(uri.host, uri.port)
      conn.use_ssl = (uri.scheme == "https")
      conn.open_timeout = 3
      conn.read_timeout = STATS_READ_TIMEOUT
      conn.start do |http|
        response = http.request(Net::HTTP::Get.new(uri))
        raise Error, "docker API GET #{uri.path} → #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        response.body.to_s
      end
    rescue SystemCallError, SocketError, Timeout::Error, IOError => e
      raise Error, "docker API unreachable: #{e.message}"
    end

    # Compute CPU% and memory from a Docker stats document (cgroup v2 shape, with
    # v1 fallbacks). CPU is only computed when there's a valid prior sample —
    # otherwise cpu_pct is nil rather than a bogus first-read number.
    def parse_stats(doc)
      mem    = doc["memory_stats"] || {}
      mstats = mem["stats"] || {}
      usage  = mem["usage"].to_i
      offset = (mstats["inactive_file"] || mstats["cache"] || 0).to_i
      mem_bytes = usage - offset
      mem_limit = mem["limit"]
      mem_pct   = mem_limit.to_i.positive? ? (mem_bytes.to_f / mem_limit * 100) : nil

      { cpu_pct: cpu_percent(doc), mem_bytes: mem_bytes, mem_limit: mem_limit, mem_pct: mem_pct }
    end

    def cpu_percent(doc)
      cpu    = doc["cpu_stats"] || {}
      precpu = doc["precpu_stats"] || {}
      cur    = cpu["cpu_usage"] || {}
      prev   = precpu["cpu_usage"] || {}

      cpu_delta = cur["total_usage"].to_i - prev["total_usage"].to_i
      sys_delta = cpu["system_cpu_usage"].to_i - precpu["system_cpu_usage"].to_i
      cpus      = cpu["online_cpus"] || cur["percpu_usage"]&.length || 1

      # Guard against the first sample (no prior reading) producing a bogus value.
      return nil unless precpu["system_cpu_usage"].to_i.positive? && sys_delta.positive? && cpu_delta >= 0

      (cpu_delta.to_f / sys_delta) * cpus * 100
    end

    def mapper
      @mapper ||= mapper_for(inspect_all)
    end

    def mapper_for(inspects)
      ContainerMapper.new(inspects)
    end

    def inspect_all
      list = get("/containers/json", all: 1)
      Array(list).filter_map do |entry|
        inspect(entry["Id"])
      rescue Error
        # The container vanished between the list and the inspect — e.g. it was
        # just removed (the listing is a snapshot). Skip it instead of 500ing.
        nil
      end
    end

    def inspect(id)
      get("/containers/#{id}/json")
    end

    def lifecycle(container, action)
      id = container.respond_to?(:id) ? container.id : container
      post("/containers/#{id}/#{action}")
      true
    end

    PROXY_CONTAINER = "kamal-proxy"

    # POST /containers/kamal-proxy/exec → { "Id" => "<execId>" }
    def create_exec(cmd)
      body = { "AttachStdout" => true, "AttachStderr" => true, "Cmd" => cmd }
      doc = JSON.parse(post_json("/containers/#{PROXY_CONTAINER}/exec", body))
      doc.fetch("Id")
    rescue JSON::ParserError, KeyError
      raise Error, "docker exec create returned no Id"
    end

    # POST /exec/{id}/start — runs the command (Detach:false blocks until done).
    def start_exec(exec_id)
      post_json("/exec/#{exec_id}/start", { "Detach" => false, "Tty" => false })
    end

    # GET /exec/{id}/json → { "ExitCode" => 0, "Running" => false, … }
    def inspect_exec(exec_id)
      get("/exec/#{exec_id}/json")&.fetch("ExitCode", nil)
    end

    SENSITIVE = /(SECRET|PASSWORD|TOKEN|KEY|DATABASE_URL|REDIS_URL.*PASSWORD|_PW)/i
    def sensitive?(key)
      key.to_s.match?(SENSITIVE) && !key.to_s.match?(/\AKAMAL_VERSION\z/)
    end

    # ---- HTTP --------------------------------------------------------------

    def get(path, query = {})
      body = get_raw(path, query)
      body.empty? ? nil : JSON.parse(body)
    rescue JSON::ParserError
      nil
    end

    def get_raw(path, query = {})
      request(Net::HTTP::Get.new(uri_for(path, query)))
    end

    def post(path, query = {})
      request(Net::HTTP::Post.new(uri_for(path, query)))
    end

    # POST with a JSON body (used by the exec API). Returns the raw response body.
    def post_json(path, payload)
      req = Net::HTTP::Post.new(uri_for(path))
      req["Content-Type"] = "application/json"
      req.body = JSON.generate(payload)
      request(req)
    end

    def delete(path, query = {})
      request(Net::HTTP::Delete.new(uri_for(path, query)))
    end

    def uri_for(path, query = {})
      uri = @base.dup
      uri.path = path
      uri.query = URI.encode_www_form(query) if query.present?
      uri
    end

    def request(req)
      response = http.request(req)
      unless response.is_a?(Net::HTTPSuccess) || response.is_a?(Net::HTTPNoContent)
        raise Error, "docker API #{req.method} #{req.path} → #{response.code}"
      end

      response.body.to_s
    rescue SystemCallError, SocketError, Timeout::Error, Net::OpenTimeout => e
      raise Error, "docker API unreachable: #{e.message}"
    end

    def http
      @http ||= Net::HTTP.new(@base.host, @base.port).tap do |h|
        h.use_ssl = (@base.scheme == "https")
        h.open_timeout = 3
        h.read_timeout = 10
      end
    end

    # Docker multiplexes stdout/stderr with an 8-byte frame header when no TTY.
    # Strip frame headers if present, then split into lines.
    def parse_log_stream(raw, tail)
      lines = demux(raw).each_line.map(&:chomp).reject(&:blank?)
      # tail may be the string "all" (Docker already returned everything it has);
      # only slice when it's an integer count — Array#last("all") would raise.
      lines = lines.last(tail) if tail.is_a?(Integer)
      lines.map { |line| parse_log_line(line) }
    end

    def demux(raw)
      bytes = raw.b
      return raw unless bytes.length >= 8 && [ 0, 1, 2 ].include?(bytes.getbyte(0)) && bytes.getbyte(1).zero?

      out = +""
      offset = 0
      while offset + 8 <= bytes.length
        size = bytes.byteslice(offset + 4, 4).unpack1("N")
        offset += 8
        out << bytes.byteslice(offset, size).to_s
        offset += size
      end
      out.force_encoding("UTF-8").scrub
    end

    # Lines arrive as "<rfc3339-ts> <message>"; derive a coarse level from text.
    def parse_log_line(line)
      ts, _, message = line.partition(" ")
      time = (Time.zone.parse(ts).strftime("%H:%M:%S.%L") rescue ts)
      { time: time, level: log_level(message), message: message }
    end

    def log_level(message)
      case message
      when /\b(ERROR|FATAL|Exception)\b/i then "error"
      when /\b(WARN|Slow)\b/i             then "warn"
      when /\bDEBUG\b/i                   then "debug"
      else "info"
      end
    end
  end
end
