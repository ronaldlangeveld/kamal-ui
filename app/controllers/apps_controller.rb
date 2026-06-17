# frozen_string_literal: true

class AppsController < ApplicationController
  def show
    @current_nav = :dashboard
    @app = docker.apps.find { |a| a.service == params[:id] }
    return redirect_to(root_path, alert: "Unknown service #{params[:id]}.") unless @app

    @primary    = @app.containers.find { |c| c.role == "web" } || @app.containers.first
    @env        = @primary ? docker.env(@primary.id) : []
    @logs       = @primary ? docker.logs(@primary, tail: 50) : []
    @log_dom_id = "logs"
    @stats      = docker.stats_for(@app.containers.select(&:running?))
  end

  # Bulk-remove a role's retained (non-running) containers. Enqueues one
  # ContainerActionJob per container; each writes its own ActionLog + toast.
  def prune
    app = docker.apps.find { |a| a.service == params[:id] }
    return redirect_to(root_path, alert: "Unknown service #{params[:id]}.") unless app

    role = app.roles.find { |r| r.name == params[:role] }
    return redirect_to(app_path(app.service), alert: "Unknown role #{params[:role]}.") unless role

    targets = role.prunable
    targets.each do |container|
      ContainerActionJob.perform_later(
        container_id: container.id, action: "remove",
        actor: current_user.email_address, target: container.short_name
      )
    end

    redirect_to app_path(app.service),
      notice: "Pruning #{pluralize(targets.size, "retained container")} for #{role.name}."
  end

  # Polled log tail → replaces the log viewer body with the last N lines.
  def logs
    container = docker.container(params[:container])
    return head(:not_found) unless container

    @lines  = docker.logs(container, tail: (params[:tail] || 50).to_i)
    @dom_id = "logs"

    respond_to do |format|
      format.turbo_stream
      format.html { render partial: "components/log_viewer", locals: { lines: @lines, dom_id: @dom_id } }
    end
  end
end
