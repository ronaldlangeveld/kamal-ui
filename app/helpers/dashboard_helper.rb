# frozen_string_literal: true

module DashboardHelper
  # The *current* containers shown across apps + accessories + proxy (retained
  # old versions are already excluded from app roles).
  def current_containers(apps, accessories, proxy)
    list = apps.flat_map { |a| a.roles.flat_map(&:containers) }
    list += accessories.map(&:container)
    list << proxy if proxy
    list.compact
  end

  def containers_running(containers)
    containers.count(&:running?)
  end

  def containers_starting(containers)
    containers.count { |c| c.health == "starting" }
  end

  def containers_unhealthy(containers)
    containers.count { |c| c.health == "unhealthy" }
  end

  # Services with at least one role that has no running container.
  def down_services(apps)
    apps.select { |a| a.roles.any?(&:down?) }
  end

  def stale_total(apps)
    apps.sum { |a| a.roles.sum(&:stale_count) }
  end

  # Per-app header chips: running count per role, colored by state.
  def service_summary(app)
    app.roles.map do |role|
      status =
        if role.down? then "stopped"
        elsif role.containers.any? { |c| c.health == "starting" } then "starting"
        else "running"
        end
      [ "#{role.running_count} #{role.name}", status ]
    end
  end

  # Overall banner status. Driven by *current* state, not retained history:
  # a down role or an unhealthy container is "Attention"; a starting container
  # is "Settling"; otherwise everything's up.
  def overall_status(apps, containers)
    return "stopped" if down_services(apps).any? || containers_unhealthy(containers).positive?
    return "starting" if containers_starting(containers).positive?

    "running"
  end

  def overall_label(apps, containers)
    case overall_status(apps, containers)
    when "running"  then "All up"
    when "starting" then "Settling"
    else "Attention"
    end
  end

  # A warm, human one-liner for the dashboard hero, matched to overall_status.
  # Reassurance first when healthy; specific and calm when something needs eyes.
  def overall_headline(apps, containers)
    case overall_status(apps, containers)
    when "running"
      "Everything's running smoothly."
    when "starting"
      "Almost there — a container or two is still settling in."
    else
      down = down_services(apps)
      if down.any?
        "#{pluralize(down.size, 'service')} #{down.size == 1 ? 'needs' : 'need'} a look."
      else
        "A container is reporting unhealthy — worth a look."
      end
    end
  end
end
