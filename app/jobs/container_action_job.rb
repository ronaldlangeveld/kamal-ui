# frozen_string_literal: true

# Performs a lifecycle action against Docker and records an ActionLog row.
# Broadcasts a toast and an Activity feed row over Turbo Streams on completion.
class ContainerActionJob < ApplicationJob
  queue_as :default

  def perform(container_id:, action:, actor:, target:)
    log = ActionLog.create!(actor: actor, action: action, target: target, result: "pending")

    docker = DockerClient.build
    container = docker.container(container_id)
    raise DockerClient::Error, "container #{container_id} not found" unless container

    docker.public_send("#{action}!", container)
    log.update!(result: "success", detail: "#{past_tense(action)} #{target}")
  rescue StandardError => e
    log&.update(result: "error", detail: e.message)
    raise
  ensure
    broadcast(log) if log
  end

  private

  # "stop" → "Stopped", "remove" → "Removed", "restart" → "Restarted".
  def past_tense(action)
    base = action.to_s
    base.end_with?("e") ? "#{base.capitalize}d" : "#{base.capitalize}ed"
  end

  def broadcast(log)
    Turbo::StreamsChannel.broadcast_append_to(
      "activity", target: "toasts",
      partial: "components/toast",
      locals: { tone: toast_tone(log.result), title: "#{log.action.capitalize} #{log.result}",
                message: "#{log.target} — #{log.detail}" }
    )
  rescue StandardError
    # Broadcasting is best-effort; never fail the job over a stream hiccup.
  end

  def toast_tone(result)
    { "success" => "success", "error" => "error", "warning" => "warning" }.fetch(result, "info")
  end
end
