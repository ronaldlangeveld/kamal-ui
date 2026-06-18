# frozen_string_literal: true

class DashboardController < ApplicationController
  def index
    @current_nav = :dashboard
    @apps        = docker.apps
    @accessories = docker.accessories
    @proxy       = docker.proxy

    # CPU/memory for the running app containers shown in the crow. Read from the
    # latest persisted samples (written every 30s by MetricsCollectionJob) — no
    # live Docker call on render. A container with no sample yet renders as "—".
    running = @apps.flat_map { |a| a.roles.flat_map(&:containers) }.select(&:running?)
    @stats  = MetricSample.latest_by_container(running.map(&:id))
  end
end
