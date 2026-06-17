# frozen_string_literal: true

# Select the DockerClient backend from the environment.
#   KAMAL_UI_DOCKER_BACKEND = "fake" (default) | "local"
#
# Fake is the default everywhere so the app boots and renders realistic data with
# no Docker present. Set "local" (and DOCKER_HOST) in production to talk to the
# docker-socket-proxy.
Rails.application.config.to_prepare do
  DockerClient.backend = ENV.fetch("KAMAL_UI_DOCKER_BACKEND", "fake").to_sym
end
