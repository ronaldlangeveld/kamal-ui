# frozen_string_literal: true

class DomainsController < ApplicationController
  def index
    @current_nav = :domains
    @domains = docker.domains
  end
end
