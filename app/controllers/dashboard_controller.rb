# frozen_string_literal: true

class DashboardController < ApplicationController
  def index
    @current_nav = :dashboard
    @apps        = docker.apps
    @accessories = docker.accessories
    @proxy       = docker.proxy
  end
end
