# frozen_string_literal: true

module Topology
  # A routed host parsed from kamal-proxy.state.
  Domain = Struct.new(:host, :service, :path_prefix, :target, :tls, :state, keyword_init: true)
end
