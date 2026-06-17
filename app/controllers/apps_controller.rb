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
