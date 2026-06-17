# frozen_string_literal: true

module Topology
  # A role within an app (web/job/…) holding its containers.
  Role = Struct.new(:name, :containers, keyword_init: true) do
    def containers
      Array(self[:containers])
    end
  end
end
