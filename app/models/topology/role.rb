# frozen_string_literal: true

module Topology
  # A role within an app (web/job/…). `containers` holds the *current* replicas
  # (the running ones, or one representative when the role is down); older
  # retained versions are counted in `stale_count`, not listed.
  Role = Struct.new(:name, :containers, :stale_count, keyword_init: true) do
    def containers
      Array(self[:containers])
    end

    def stale_count
      self[:stale_count].to_i
    end

    def running_count
      containers.count(&:running?)
    end

    # No running container = the role is down (every replica has exited).
    def down?
      containers.none?(&:running?)
    end
  end
end
