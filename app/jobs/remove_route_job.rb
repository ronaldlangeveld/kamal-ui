# frozen_string_literal: true

# Removes an orphaned kamal-proxy route (a service whose containers are gone) by
# running `kamal-proxy remove <service>` in the kamal-proxy container, then
# records an ActionLog and broadcasts a toast — mirroring ContainerActionJob.
#
# The server-side orphan gate lives in ProxyRoutesController; this job assumes
# the route was already verified orphaned at enqueue time.
class RemoveRouteJob < ApplicationJob
  queue_as :default

  def perform(service:, actor:, target:)
    log = ActionLog.create!(actor: actor, action: "remove_route", target: target, result: "pending")

    DockerClient.build.remove_route!(service)
    log.update!(result: "success", detail: "Removed route #{target}")
  rescue StandardError => e
    log&.update(result: "error", detail: e.message)
    raise
  ensure
    broadcast(log) if log
  end

  private

  def broadcast(log)
    Turbo::StreamsChannel.broadcast_append_to(
      "activity", target: "toasts",
      partial: "components/toast",
      locals: { tone: toast_tone(log.result), title: "Route remove #{log.result}",
                message: "#{log.target} — #{log.detail}" }
    )
  rescue StandardError
    # Broadcasting is best-effort; never fail the job over a stream hiccup.
  end

  def toast_tone(result)
    { "success" => "success", "error" => "error", "warning" => "warning" }.fetch(result, "info")
  end
end
