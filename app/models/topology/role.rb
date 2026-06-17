# frozen_string_literal: true

module Topology
  # A role within an app (web/job/…). `containers` holds the *current* replicas
  # (the running ones, or one representative when the role is down); older
  # retained versions live in `retained` (not shown on the dashboard, but listed
  # on the app-detail page so they can be pruned). `stale_count` == retained.size.
  Role = Struct.new(:name, :containers, :retained, keyword_init: true) do
    def containers
      Array(self[:containers])
    end

    # Retained = old/dead versions kept for rollback. Removable on app detail.
    def retained
      Array(self[:retained])
    end

    def stale_count
      retained.size
    end

    def running_count
      containers.count(&:running?)
    end

    # No running container = the role is down (every replica has exited).
    def down?
      containers.none?(&:running?)
    end

    # The retained containers that are safe to bulk-prune (non-running). A "down"
    # role's single representative lives in `containers`, never here, so prune
    # never silently takes down the role's only visible container.
    def prunable
      retained.reject(&:running?)
    end
  end
end
