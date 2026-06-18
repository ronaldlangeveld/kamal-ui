# frozen_string_literal: true

# Removes an ORPHANED kamal-proxy route — a service whose route lingers in
# kamal-proxy after its containers are gone, so `kamal` can no longer tear it
# down. CSRF-protected DELETE that enqueues a RemoveRouteJob.
#
# SECURITY: the orphan status is RECOMPUTED here from the live container list —
# never trusted from the client. If any container backs the service, the request
# is rejected. A live route is therefore impossible to remove via a crafted
# request, no matter what the UI showed.
class ProxyRoutesController < ApplicationController
  def destroy
    service = params[:service].to_s
    domain  = docker.domains.find { |d| d.service == service }
    return reject("Unknown route #{service}.") unless domain

    unless Topology.orphaned_route?(domain, docker.container_services)
      return reject("Route #{service} is still backed by containers and cannot be removed.")
    end

    RemoveRouteJob.perform_later(
      service: service,
      actor: current_user.email_address,
      target: domain.host
    )

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.append("toasts", partial: "components/toast",
          locals: { tone: "info", title: "Route removal queued",
                    message: "#{domain.host} (#{service}) — removing orphaned route." })
      end
      format.html { redirect_to domains_path, notice: "Route removal queued for #{domain.host}." }
    end
  end

  private

  def reject(message)
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.append("toasts", partial: "components/toast",
          locals: { tone: "error", title: "Route not removable", message: message }),
          status: :unprocessable_entity
      end
      format.html { redirect_to domains_path, alert: message }
    end
  end
end
