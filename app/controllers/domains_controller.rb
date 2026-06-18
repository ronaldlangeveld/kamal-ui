# frozen_string_literal: true

class DomainsController < ApplicationController
  def index
    @current_nav = :domains
    @domains = docker.domains
    # Compute orphaned status once per service (a route whose exact service has no
    # container). The Remove action only shows for these; the controller
    # re-verifies on submit.
    services = docker.container_services
    @orphaned = @domains.each_with_object({}) do |d, h|
      h[d.service] = Topology.orphaned_route?(d, services) unless h.key?(d.service)
    end
  end
end
