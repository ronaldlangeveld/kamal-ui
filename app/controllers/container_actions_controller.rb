# frozen_string_literal: true

# Lifecycle endpoints (start/stop/restart). CSRF-protected POSTs that enqueue a
# ContainerActionJob; the job performs the Docker action and writes an ActionLog.
class ContainerActionsController < ApplicationController
  ACTIONS = %w[start stop restart remove].freeze

  def create
    action = params[:container_action].to_s
    return head(:bad_request) unless ACTIONS.include?(action)

    container = docker.container(params[:container_id])
    return head(:not_found) unless container

    ContainerActionJob.perform_later(
      container_id: container.id,
      action: action,
      actor: current_user.email_address,
      target: container.short_name
    )

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.append("toasts", partial: "components/toast",
          locals: { tone: "info", title: "#{action.capitalize} queued",
                    message: "#{container.short_name} — #{action} is running." })
      end
      format.html { redirect_back fallback_location: root_path, notice: "#{action.capitalize} queued for #{container.short_name}." }
    end
  end
end
