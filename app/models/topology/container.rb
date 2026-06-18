# frozen_string_literal: true

module Topology
  # A single Docker container, reconstructed into Kamal's model.
  # Responds to exactly the methods _container_row.html.erb expects.
  Container = Struct.new(
    :id, :status, :health, :short_name, :version, :image,
    :started_at, :ports, :role, :service, :kind, :destination,
    keyword_init: true
  ) do
    def health
      self[:health] || "none"
    end

    def ports
      Array(self[:ports])
    end

    # Humanized uptime derived from #started_at (e.g. "4d 6h", "2m", "—").
    def uptime
      return "—" unless started_at && %w[running restarting].include?(status)

      Topology.humanize_duration(Time.current - started_at)
    end

    def proxy?
      kind == "proxy"
    end

    def accessory?
      kind == "accessory"
    end

    def running?
      status == "running"
    end

    # Image without its :tag / @digest. For app containers the tag is the deploy
    # SHA (already shown in the version column), and the full string overflows
    # the row. Strips only the tag, never the registry's host:port.
    #   ghcr.io/me/app:<sha>          → ghcr.io/me/app
    #   localhost:5555/me/app:<sha>   → localhost:5555/me/app
    def image_repo
      img    = image.to_s
      slash  = img.rindex("/")
      prefix = slash ? img[0..slash] : ""
      name   = (slash ? img[(slash + 1)..] : img).to_s
      prefix + name.split("@").first.to_s.split(":").first.to_s
    end

    # kamal-proxy renames drained containers "<name>_replaced_<hex>". These are
    # internal leftovers, never real replicas — we filter them out everywhere
    # (Topology::REPLACED_MARKER is the shared definition of the marker).
    def replaced?
      short_name.to_s.include?(Topology::REPLACED_MARKER)
    end
  end
end
