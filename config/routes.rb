Rails.application.routes.draw do
  # Health check (unauthenticated) for load balancers / uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  # Auth
  resource :session, only: %i[new create destroy]

  # Monitoring
  resources :apps, only: :show, param: :id do
    member do
      get :logs
      # Per-service CPU/Memory time series (JSON) for the charts.
      get :metrics
      # Bulk-remove a role's retained (non-running) containers. CSRF-protected.
      post :prune
    end
  end
  resources :domains, only: :index
  # kamal-proxy per-request access log (parsed from its container stdout).
  get "requests" => "proxy#index", as: :proxy_requests
  get "activity" => "activity#index", as: :activity

  # Dashboard fleet chart data (JSON): last-30-minutes CPU/Memory time series,
  # one line per running container. Polled by the fleet_chart Stimulus controller.
  get "resources" => "dashboard#resource_series", as: :resources

  # Lifecycle (mutating, CSRF-protected POSTs)
  post "containers/:container_id/action" => "container_actions#create", as: :container_action

  # Orphaned-route removal (mutating, CSRF-protected). The controller re-checks
  # orphan status server-side and rejects if any container backs the service.
  delete "proxy_routes/:service" => "proxy_routes#destroy", as: :proxy_route, constraints: { service: %r{[^/]+} }

  # Dashboard is home.
  root to: "dashboard#index"
end
