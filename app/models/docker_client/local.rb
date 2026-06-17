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
      Array(doc.dig("Config", "Env")).map do |pair|
        key, value = pair.to_s.split("=", 2)
        secret = sensitive?(key)
        { key: key, value: secret ? "secret" : value, secret: secret }
      end
    end

    def logs(container, tail: 200, since: nil)
      id = container.respond_to?(:id) ? container.id : container
      query = { stdout: 1, stderr: 1, timestamps: 1, tail: tail }
      query[:since] = since.to_i if since
      raw = get_raw("/containers/#{id}/logs", query)
      parse_log_stream(raw, tail)
    end

    def start!(container)   = lifecycle(container, "start")
    def stop!(container)    = lifecycle(container, "stop")
    def restart!(container) = lifecycle(container, "restart")

    def healthy?
      get("/_ping") || true
      true
    rescue Error
      false
    end

    private

    def mapper
      @mapper ||= mapper_for(inspect_all)
    end

    def mapper_for(inspects)
      ContainerMapper.new(inspects)
    end

    def inspect_all
      list = get("/containers/json", all: 1)
      Array(list).map { |entry| inspect(entry["Id"]) }
    end

    def inspect(id)
      get("/containers/#{id}/json")
    end

    def lifecycle(container, action)
      id = container.respond_to?(:id) ? container.id : container
      post("/containers/#{id}/#{action}")
      true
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
      text = demux(raw)
      text.each_line.map(&:chomp).reject(&:blank?).last(tail).map { |line| parse_log_line(line) }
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
