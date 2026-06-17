# frozen_string_literal: true

module Topology
  # A Kamal app: one service (+ destination) grouping roles → containers.
  # Responds to exactly the methods _service.html.erb expects.
  App = Struct.new(:service, :destination, :roles, keyword_init: true) do
    def roles
      Array(self[:roles])
    end

    def containers
      roles.flat_map(&:containers)
    end

    def version
      containers.map(&:version).compact.first
    end

    def image
      containers.map(&:image).compact.first
    end
  end
end
