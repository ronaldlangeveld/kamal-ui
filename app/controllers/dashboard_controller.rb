# frozen_string_literal: true

class DashboardController < ApplicationController
  def index
    @current_nav = :dashboard
    @apps        = docker.apps
    @accessories = docker.accessories
    @proxy       = docker.proxy

    # Live CPU/memory for the running app containers shown in the crow. Fetched
    # in parallel; missing/failed reads simply render as "—" in the row.
    running = @apps.flat_map { |a| a.roles.flat_map(&:containers) }.select(&:running?)
    @stats  = docker.stats_for(running)
  end
end
