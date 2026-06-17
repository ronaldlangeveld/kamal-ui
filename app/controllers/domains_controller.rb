# frozen_string_literal: true

class DomainsController < ApplicationController
  def index
    @current_nav = :domains
    @domains = docker.domains
    # Compute orphaned status once (a route with no backing container). The
    # Remove action only shows for these; the controller re-verifies on submit.
    names = docker.container_names
    @orphaned = @domains.each_with_object({}) do |d, h|
      h[d.service] ||= Topology.orphaned_route?(d, names)
    end
  end
end
