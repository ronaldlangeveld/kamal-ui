# frozen_string_literal: true

module DashboardHelper
  # Flatten apps + accessories + proxy into every container for rollups.
  def all_containers(apps, accessories, proxy)
    list = apps.flat_map(&:containers)
    list += accessories.map(&:container)
    list << proxy if proxy
    list.compact
  end

  def containers_running(containers)
    containers.count { |c| c.status == "running" }
  end

  def containers_healthy(containers)
    containers.count { |c| c.health == "healthy" }
  end

  def containers_starting(containers)
    containers.count { |c| c.health == "starting" }
  end

  # Per-app header chips: [["2 web", "running"], ["1 job", "starting"]]
  def service_summary(app)
    app.roles.map do |role|
      status = role.containers.any? { |c| c.health == "starting" } ? "starting" : "running"
      [ "#{role.containers.size} #{role.name}", status ]
    end
  end

  # Overall banner pill status across all containers.
  def overall_status(containers)
    return "stopped" if containers.any? { |c| c.status == "exited" }
    return "starting" if containers_starting(containers).positive?

    "running"
  end

  def overall_label(containers)
    case overall_status(containers)
    when "running"  then "All healthy"
    when "starting" then "Settling"
    else "Attention"
    end
  end
end
