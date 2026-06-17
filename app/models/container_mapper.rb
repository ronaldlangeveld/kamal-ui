# frozen_string_literal: true

# Translates Docker Engine API JSON (container *inspect* documents) into the
# Topology::* read models, applying Kamal's labelling conventions.
#
# Mapping rules (verified against Kamal):
#   * kind: name == "kamal-proxy" → proxy; has a `role` label → app;
#           else (service label, no role) → accessory.
#   * apps grouped by `service` (+ `destination`) label → roles by `role` label.
#   * version: last segment of name "<service>-<role>-<dest>-<sha>", else KAMAL_VERSION env.
#   * accessory display name: the `service` label value (e.g. "blog-mysql").
#   * status: .State.Status; health: .State.Health.Status (or "none").
#   * ports: .NetworkSettings.Ports / .HostConfig.PortBindings; started_at: .State.StartedAt.
class ContainerMapper
  PROXY_NAME = "kamal-proxy"

  # @param inspects [Array<Hash>] parsed container inspect JSON documents
  def initialize(inspects)
    @inspects = Array(inspects)
  end

  def containers
    @containers ||= @inspects.map { |doc| build_container(doc) }
  end

  def apps
    grouped = containers.select { |c| c.kind == "app" }.group_by { |c| [ c.service, c.destination ] }

    grouped.map do |(service, destination), app_containers|
      roles = app_containers.group_by(&:role).map do |role_name, role_containers|
        Topology::Role.new(name: role_name, containers: role_containers)
      end
      Topology::App.new(service: service, destination: destination, roles: roles)
    end
  end

  def accessories
    containers.select { |c| c.kind == "accessory" }.map do |c|
      Topology::Accessory.new(name: c.service, service: accessory_parent(c.service), container: c)
    end
  end

  def proxy
    containers.find { |c| c.kind == "proxy" }
  end

  private

  def build_container(doc)
    name   = container_name(doc)
    labels = doc.dig("Config", "Labels") || {}
    state  = doc["State"] || {}
    kind   = detect_kind(name, labels)

    container = Topology::Container.new(
      id: doc["Id"] || doc["ID"],
      status: state["Status"],
      health: state.dig("Health", "Status") || "none",
      short_name: name,
      version: version_for(name, doc),
      image: doc.dig("Config", "Image") || doc["Image"],
      started_at: parse_time(state["StartedAt"]),
      ports: ports_for(doc),
      role: labels["role"],
      service: service_for(doc, kind, labels),
      kind: kind
    )
    container.destination = labels["destination"]
    container
  end

  # `service` for app containers is the service label; an accessory keeps the
  # service label as its display name (e.g. "blog-mysql"); a `destination`
  # accessor is carried for grouping.
  def detect_kind(name, labels)
    return "proxy" if name == PROXY_NAME
    return "app" if labels["role"].present?
    return "accessory" if labels["service"].present?

    "app"
  end

  def service_for(doc, kind, labels)
    return "kamal" if kind == "proxy"

    labels["service"]
  end

  # Carried on the struct via destination read off the label for app grouping.
  def container_name(doc)
    raw = doc["Name"] || doc.dig("Config", "Hostname") || ""
    raw.sub(%r{\A/}, "")
  end

  # Version = trailing SHA of "<service>-<role>-<dest>-<sha>", else KAMAL_VERSION.
  def version_for(name, doc)
    from_env = env_value(doc, "KAMAL_VERSION")
    return from_env if from_env.present?

    segments = name.to_s.split("-")
    last = segments.last
    return last if last && last.match?(/\A[0-9a-f]{7,40}\z/i)

    nil
  end

  def ports_for(doc)
    bindings = doc.dig("NetworkSettings", "Ports") || doc.dig("HostConfig", "PortBindings") || {}
    bindings.filter_map do |container_port, host|
      cport = container_port.to_s.split("/").first
      host_port = Array(host).filter_map { |h| h.is_a?(Hash) ? h["HostPort"] : nil }.first
      host_port.present? ? "#{host_port}→#{cport}" : cport
    end.uniq
  end

  def parse_time(value)
    return nil if value.blank? || value.to_s.start_with?("0001-01-01")

    Time.zone.parse(value.to_s)
  rescue ArgumentError
    nil
  end

  def env_value(doc, key)
    Array(doc.dig("Config", "Env")).each do |pair|
      k, v = pair.to_s.split("=", 2)
      return v if k == key
    end
    nil
  end

  # An accessory labelled "blog-mysql" belongs to the "blog" service.
  def accessory_parent(name)
    name.to_s.split("-").first
  end
end
