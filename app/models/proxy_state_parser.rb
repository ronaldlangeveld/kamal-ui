# frozen_string_literal: true

# Parses kamal-proxy.state (a JSON array of service entries) into Topology::Domain
# rows. TLS reflects *configuration*, not live cert status (see UI copy).
#
# Per service element:
#   options.hosts[]          → one Domain per host (empty ⇒ "*")
#   options.path_prefixes[]  → path_prefix
#   active_targets[]         → target
#   tls: letsencrypt if tls_enabled && acme_directory set;
#        custom      if tls_enabled with a cert path;
#        off         otherwise
#   state from pause_controller.state int: 0 → active, 1 → paused, 2 → stopped
class ProxyStateParser
  STATES = { 0 => "active", 1 => "paused", 2 => "stopped" }.freeze

  def self.parse_file(path)
    return [] unless path && File.exist?(path)

    parse(File.read(path))
  rescue Errno::ENOENT, Errno::EACCES
    []
  end

  def self.parse(json)
    new(JSON.parse(json)).domains
  rescue JSON::ParserError
    []
  end

  def initialize(data)
    @data = data
  end

  def domains
    services.flat_map { |service, entry| rows_for(service, entry) }
  end

  private

  # The real kamal-proxy.state is a JSON ARRAY of {"name": …, "options": {…}, …}
  # objects (the service name is the top-level "name" field). Some builds may use
  # a {"<name>" => {…}} hash instead; we handle both. "service" and the hash key
  # are fallbacks only.
  def services
    case @data
    when Hash  then @data.map { |key, entry| [ service_name(entry, key), entry ] }
    when Array then @data.map { |entry| [ service_name(entry, nil), entry ] }
    else []
    end
  end

  def service_name(entry, key)
    return key unless entry.is_a?(Hash)

    entry["name"].presence || entry["service"].presence || key
  end

  def rows_for(service, entry)
    options = entry["options"] || {}
    hosts   = Array(options["hosts"])
    hosts   = [ "" ] if hosts.empty?
    path    = Array(options["path_prefixes"]).first
    target  = Array(entry["active_targets"]).first || entry["target"]
    tls     = tls_mode(options)
    state   = STATES.fetch(entry.dig("pause_controller", "state").to_i, "active")

    hosts.map do |host|
      Topology::Domain.new(
        host: host.presence || "*",
        service: service,
        path_prefix: path || "/",
        target: target,
        tls: tls,
        state: state
      )
    end
  end

  def tls_mode(options)
    return "off" unless options["tls_enabled"]
    return "letsencrypt" if options["acme_directory"].present?
    return "custom" if options["certificate_path"].present? || options["tls_certificate_path"].present?

    "letsencrypt"
  end
end
