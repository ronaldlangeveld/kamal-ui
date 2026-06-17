# frozen_string_literal: true

module Topology
  # An accessory (db/redis/…): a container with a service label but no role label.
  Accessory = Struct.new(:name, :service, :container, keyword_init: true)
end
