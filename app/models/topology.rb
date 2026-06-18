# frozen_string_literal: true

# Read-model value objects hydrated from Docker. Namespaced to avoid clashing
# with the `kamal` gem's top-level `Kamal` constant.
module Topology
  # kamal-proxy renames drained containers "<name>_replaced_<hex>" — internal
  # leftovers, never real replicas. Filtered out everywhere (build_apps,
  # Container#replaced?, orphaned_route?).
  REPLACED_MARKER = "_replaced_"

  module_function

  # Group raw containers into apps → roles → current replicas.
  #
  # The Docker daemon remembers every container Kamal ever ran (it retains old
  # versions for rollback, default 5), so a naive grouping shows dozens of dead
  # rows. We therefore: drop kamal-proxy "_replaced_" leftovers, group by
  # service+destination then role, and keep only the *current* replicas per role
  # (the running ones — or one representative if the role is down), counting the
  # rest as `stale_count`. Shared by ContainerMapper (live) and the Fake backend.
  def build_apps(containers)
    Array(containers)
      .select { |c| c.kind == "app" && !c.replaced? }
      .group_by { |c| [ c.service, c.destination ] }
      .sort_by { |(service, destination), _| [ service.to_s, destination.to_s ] }
      .map do |(service, destination), list|
        roles = list.group_by(&:role).sort_by { |name, _| name.to_s }.map do |name, role_containers|
          current, stale = partition_current(role_containers)
          Role.new(name: name, containers: current, retained: stale)
        end
        App.new(service: service, destination: destination, roles: roles)
      end
  end

  # Split a role's containers into [current, stale]. Current = the running
  # replicas; if none run, keep the most recently started one so the role still
  # shows (flagged down) and everything else is stale.
  def partition_current(containers)
    # Most-recently-started first; tie-break on id so ordering is stable across
    # refreshes (the first running replica becomes the role's "primary").
    by_recency = Array(containers).sort_by { |c| [ -(c.started_at || Time.at(0)).to_i, c.id.to_s ] }
    running = by_recency.select(&:running?)

    if running.any?
      [ running, by_recency - running ]
    else
      [ by_recency.first(1), by_recency.drop(1) ]
    end
  end

  # A route is ORPHANED when no REAL container (any status — running OR exited)
  # has a short_name starting with "<service>-". Kamal names containers
  # "<service>-<role>[-<dest>]-<sha>" and the route's `service` IS that prefix
  # ("wp-web", "mary-ghost-web-mary"), so a prefix match is robust.
  #
  # kamal-proxy's drained "<name>_replaced_<hex>" leftovers DON'T count as
  # backing (Container#replaced?; build_apps drops them too). Otherwise a route
  # whose app is gone but whose drained leftovers linger — e.g. "wp-web" backed
  # only by "wp-web-<sha>_replaced_<hex>" — looks backed and can never be removed.
  #
  # When uncertain we err toward "not orphaned" (= not removable), the safe
  # direction. `container_names` is every container's short_name (incl. exited);
  # see DockerClient#container_names.
  def orphaned_route?(domain, container_names)
    # A route we can't name can't be targeted for removal — never "orphaned",
    # so the UI never tries to build a remove path for it.
    return false if domain.service.blank?

    prefix = "#{domain.service}-"
    Array(container_names).none? do |name|
      name = name.to_s
      name.start_with?(prefix) && !name.include?(REPLACED_MARKER)
    end
  end

  # Compact, humanized duration: "20d", "4d 6h", "3h 12m", "2m", "15s".
  def humanize_duration(seconds)
    seconds = seconds.to_i
    return "0s" if seconds <= 0

    days  = seconds / 86_400
    hours = (seconds % 86_400) / 3600
    mins  = (seconds % 3600) / 60
    secs  = seconds % 60

    if days.positive?
      hours.positive? ? "#{days}d #{hours}h" : "#{days}d"
    elsif hours.positive?
      mins.positive? ? "#{hours}h #{mins}m" : "#{hours}h"
    elsif mins.positive?
      "#{mins}m"
    else
      "#{secs}s"
    end
  end
end
