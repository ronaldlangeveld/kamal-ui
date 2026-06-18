# frozen_string_literal: true

class DockerClient
  # In-memory backend with realistic sample data so the app boots and demos with
  # zero Docker present. start!/stop!/restart! mutate a process-wide store so the
  # UI and tests observe state changes.
  class Fake < DockerClient
    # Process-wide so mutations survive across requests within a server boot.
    def self.store
      @store ||= Store.new
    end

    def self.reset!
      @store = Store.new
    end

    def initialize(store: self.class.store)
      super()
      @store = store
    end

    def apps
      Topology.build_apps(@store.containers.values)
    end

    def accessories
      @store.containers.values.select(&:accessory?).map do |c|
        Topology::Accessory.new(name: c.short_name, service: c.service, container: c)
      end
    end

    def proxy
      @store.containers.values.find(&:proxy?)
    end

    def domains
      @store.domains
    end

    def container(id)
      @store.containers[id]
    end

    def env(id)
      @store.env[id] || []
    end

    def logs(container, tail: 200, since: nil)
      id = container.respond_to?(:id) ? container.id : container
      @store.logs_for(id, tail: tail)
    end

    # Synthesized kamal-proxy access log — newest first, in the documented shape
    # (see ProxyRequestParser). Includes 4xx/5xx so the status color-coding shows.
    def proxy_request_log(tail: 200)
      @store.proxy_requests(tail: tail)
    end

    def start!(container)   = transition(container, status: "running", health: "starting")
    def stop!(container)    = transition(container, status: "exited",  health: "none")
    def restart!(container) = transition(container, status: "running", health: "starting", restart: true)

    # Drop the container from the store so it disappears from apps/lists.
    def remove!(container)
      id = container.respond_to?(:id) ? container.id : container
      raise Error, "unknown container: #{id}" unless @store.containers.key?(id)

      @store.containers.delete(id)
      true
    end

    # Drop every routed host for this service from the store.
    def remove_route!(service)
      @store.domains.reject! { |d| d.service == service.to_s }
      true
    end

    def container_services = @store.containers.values.map(&:service)
    def container_names    = @store.containers.values.map(&:short_name)

    def healthy? = true

    # Synthesize stable-ish usage for RUNNING containers (seeded off the id so the
    # numbers don't jump on every refresh). Non-running containers have no stats.
    def stats(container_or_id)
      id = container_or_id.respond_to?(:id) ? container_or_id.id : container_or_id
      c  = @store.containers[id]
      return nil unless c&.running?

      seed      = id.to_s.bytes.sum
      cpu_pct   = 2.0 + (seed % 59)                          # ~2–60%
      mem_bytes = (30 + (seed * 7) % 371) * 1_000_000        # ~30–400 MB
      mem_limit = (512 + (seed % 4) * 512) * 1_048_576       # 512MB–2GB
      mem_pct   = mem_bytes.to_f / mem_limit * 100
      { cpu_pct: cpu_pct, mem_bytes: mem_bytes, mem_limit: mem_limit, mem_pct: mem_pct }
    end

    private

    def transition(container, status:, health:, restart: false)
      id = container.respond_to?(:id) ? container.id : container
      c = @store.containers[id]
      raise Error, "unknown container: #{id}" unless c

      c.status = status
      c.health = health
      c.started_at = Time.current if status == "running"
      true
    end

    # ---- Sample data -------------------------------------------------------
    class Store
      attr_reader :containers, :domains, :env

      def initialize
        @containers = build_containers.index_by(&:id)
        @domains    = build_domains
        @env        = build_env
      end

      # Demo log generator. Cycles the templates (varying the timestamp) up to the
      # requested tail, capped at DEMO_MAX so the selector has something to show
      # without synthesizing thousands of lines. "all" → the demo max.
      DEMO_MAX = 300

      def logs_for(id, tail: 200)
        c = @containers[id]
        seed = id.to_s.bytes.sum
        count = tail.to_s.downcase == "all" ? DEMO_MAX : [ tail.to_i, DEMO_MAX ].min
        count = 0 if count.negative?
        Array.new(count) { |i| synth_line(c, seed + i, i) }
      end

      # ~40 realistic kamal-proxy request records, NEWEST FIRST, in the shape
      # ProxyRequestParser produces. A spread of methods/paths/statuses (incl.
      # 404s + 500s) and durations from a few ms up to ~1.5s.
      REQUEST_COUNT = 40

      def proxy_requests(tail: 200)
        n = [ tail.to_i, REQUEST_COUNT ].min
        n = REQUEST_COUNT if tail.to_s.downcase == "all"
        n = 0 if n.negative?
        # idx 0 is the most recent; older entries get older timestamps.
        Array.new(n) { |i| synth_request(i) }
      end

      private

      REQUEST_TEMPLATES = [
        [ "blog-web", "GET",    "/articles",                 "page=2", 200 ],
        [ "blog-web", "GET",    "/articles/hello-world",     nil,      200 ],
        [ "blog-web", "GET",    "/assets/application.css",   nil,      304 ],
        [ "blog-web", "POST",   "/articles",                 nil,      201 ],
        [ "blog-web", "GET",    "/articles/does-not-exist",  nil,      404 ],
        [ "blog-web", "GET",    "/up",                       nil,      200 ],
        [ "blog-web", "PUT",    "/articles/42",              nil,      200 ],
        [ "blog-web", "GET",    "/admin",                    nil,      302 ],
        [ "blog-web", "POST",   "/comments",                 nil,      500 ],
        [ "blog-web", "DELETE", "/articles/7",               nil,      204 ],
        [ "api-web",  "GET",    "/v1/users",                 "limit=50", 200 ],
        [ "api-web",  "GET",    "/v1/users/9001",            nil,      404 ],
        [ "api-web",  "POST",   "/v1/sessions",              nil,      201 ],
        [ "api-web",  "POST",   "/v1/orders",                nil,      422 ],
        [ "api-web",  "GET",    "/v1/reports/monthly",       "month=6", 200 ],
        [ "api-web",  "GET",    "/v1/search",                "q=kamal", 200 ],
        [ "api-web",  "PUT",    "/v1/users/12/profile",      nil,      200 ],
        [ "api-web",  "GET",    "/v1/internal/metrics",      nil,      500 ],
        [ "api-web",  "DELETE", "/v1/orders/88",             nil,      204 ],
        [ "api-web",  "GET",    "/v1/status",                nil,      503 ]
      ].freeze

      DURATIONS_MS = [ 3.2, 8.1, 12.5, 19.7, 34.0, 58.4, 92.6, 140.0, 310.0, 1480.0 ].freeze
      REMOTE_ADDRS = [ "1.2.3.4", "203.0.113.7", "198.51.100.22", "192.0.2.55", "10.0.0.4" ].freeze

      def synth_request(idx)
        service, method, path, query, status = REQUEST_TEMPLATES[idx % REQUEST_TEMPLATES.size]
        api      = service == "api-web"
        host     = api ? "api.acme.com" : "blog.acme.com"
        target   = api ? "10.0.0.5:4000" : "10.0.0.4:3000"
        dur_ms   = DURATIONS_MS[(idx * 3) % DURATIONS_MS.size]
        # Newest first: idx 0 is "now", each older row is ~1.7s further back.
        time = (Time.current - (idx * 1.7).seconds)
        {
          time:        time.utc.iso8601(3),
          method:      method,
          host:        host,
          path:        path,
          query:       query,
          status:      status,
          duration_ms: dur_ms,
          service:     service,
          target:      target,
          remote_addr: REMOTE_ADDRS[idx % REMOTE_ADDRS.size],
          scheme:      "https"
        }
      end

      def c(attrs)
        Topology::Container.new(**attrs)
      end

      def build_containers
        [
          c(id: "blog-web-1", status: "running", health: "healthy", short_name: "blog-web-a1b2c3d",
            version: "a1b2c3d9f4e8b21", image: "ghcr.io/acme/blog:latest", started_at: 4.days.ago,
            ports: [ "80→3000" ], role: "web", service: "blog", kind: "app", destination: "production"),
          c(id: "blog-web-2", status: "running", health: "healthy", short_name: "blog-web-7f8e9a0",
            version: "a1b2c3d9f4e8b21", image: "ghcr.io/acme/blog:latest", started_at: 4.days.ago,
            ports: [ "80→3000" ], role: "web", service: "blog", kind: "app", destination: "production"),
          c(id: "blog-job-1", status: "running", health: "starting", short_name: "blog-job-3c4d5e6",
            version: "a1b2c3d9f4e8b21", image: "ghcr.io/acme/blog:latest", started_at: 2.minutes.ago,
            ports: [], role: "job", service: "blog", kind: "app", destination: "production"),
          c(id: "api-web-1", status: "running", health: "healthy", short_name: "api-web-f9e8d7c",
            version: "f9e8d7c1a2b3c45", image: "ghcr.io/acme/api:latest", started_at: 6.hours.ago,
            ports: [ "80→4000" ], role: "web", service: "api", kind: "app", destination: "production"),
          c(id: "api-web-2", status: "running", health: "healthy", short_name: "api-web-2b1c0d9",
            version: "f9e8d7c1a2b3c45", image: "ghcr.io/acme/api:latest", started_at: 6.hours.ago,
            ports: [ "80→4000" ], role: "web", service: "api", kind: "app", destination: "production"),
          # Retained previous version (Kamal keeps old containers for rollback) —
          # should collapse into the web role's stale count, not show as a replica.
          c(id: "blog-web-old", status: "exited", health: "none", short_name: "blog-web-0ld9c0d",
            version: "0ld9c0d4e8b2a17", image: "ghcr.io/acme/blog:prev", started_at: 9.days.ago,
            ports: [], role: "web", service: "blog", kind: "app", destination: "production"),
          # kamal-proxy drained leftover — must be filtered out entirely.
          c(id: "blog-web-replaced", status: "exited", health: "none",
            short_name: "blog-web-a1b2c3d_replaced_dead00", version: "a1b2c3d9f4e8b21",
            image: "ghcr.io/acme/blog:latest", started_at: 4.days.ago, ports: [],
            role: "web", service: "blog", kind: "app", destination: "production"),
          # A fully-down service: every replica exited (deploy failed / stopped).
          c(id: "worker-web-1", status: "exited", health: "none", short_name: "worker-web-77a1f02",
            version: "77a1f02b9c3d4e5", image: "ghcr.io/acme/worker:latest", started_at: 2.hours.ago,
            ports: [], role: "web", service: "worker", kind: "app", destination: "production"),
          c(id: "worker-web-2", status: "exited", health: "none", short_name: "worker-web-66b0e91",
            version: "66b0e91a8d2c3f4", image: "ghcr.io/acme/worker:latest", started_at: 5.hours.ago,
            ports: [], role: "web", service: "worker", kind: "app", destination: "production"),
          c(id: "blog-mysql", status: "running", health: "healthy", short_name: "blog-mysql",
            version: nil, image: "mysql:8.4", started_at: 12.days.ago, ports: [ "3306" ],
            role: nil, service: "blog", kind: "accessory", destination: "production"),
          c(id: "blog-redis", status: "running", health: "healthy", short_name: "blog-redis",
            version: nil, image: "redis:7.4", started_at: 12.days.ago, ports: [ "6379" ],
            role: nil, service: "blog", kind: "accessory", destination: "production"),
          c(id: "kamal-proxy", status: "running", health: "healthy", short_name: "kamal-proxy",
            version: nil, image: "basecamp/kamal-proxy:v0.9.0", started_at: 20.days.ago,
            ports: [ "80", "443" ], role: nil, service: "kamal", kind: "proxy", destination: nil)
        ]
      end

      def build_domains
        [
          Topology::Domain.new(host: "blog.acme.com", service: "blog", path_prefix: "/",
                               target: "10.0.0.4:3000", tls: "letsencrypt", state: "active"),
          Topology::Domain.new(host: "www.acme.com", service: "blog", path_prefix: "/",
                               target: "10.0.0.4:3000", tls: "letsencrypt", state: "active"),
          Topology::Domain.new(host: "acme.com", service: "blog", path_prefix: "/",
                               target: "10.0.0.4:3000", tls: "letsencrypt", state: "active"),
          Topology::Domain.new(host: "api.acme.com", service: "api", path_prefix: "/v1",
                               target: "10.0.0.5:4000", tls: "letsencrypt", state: "active"),
          Topology::Domain.new(host: "old.acme.com", service: "blog", path_prefix: "/",
                               target: "10.0.0.4:3000", tls: "off", state: "stopped"),
          # ORPHANED route: an abandoned service whose containers are long gone, so
          # kamal can't tear down its kamal-proxy route. No container short_name
          # starts with "pixelglass-web-", so the UI flags this removable.
          Topology::Domain.new(host: "pixelglass.app", service: "pixelglass-web", path_prefix: "/",
                               target: "10.0.0.9:3000", tls: "letsencrypt", state: "active")
        ]
      end

      def build_env
        masked = lambda do |pairs|
          pairs.map { |k, v, secret| { key: k, value: secret ? "secret" : v, secret: !!secret } }
        end
        {
          "blog-web-1" => masked.call([
            [ "RAILS_ENV", "production" ], [ "WEB_CONCURRENCY", "2" ], [ "RAILS_MAX_THREADS", "5" ],
            [ "DATABASE_URL", nil, true ], [ "REDIS_URL", "redis://blog-redis:6379/0" ],
            [ "SECRET_KEY_BASE", nil, true ], [ "KAMAL_VERSION", "a1b2c3d" ]
          ]),
          "api-web-1" => masked.call([
            [ "RAILS_ENV", "production" ], [ "WEB_CONCURRENCY", "4" ],
            [ "DATABASE_URL", nil, true ], [ "KAMAL_VERSION", "f9e8d7c" ]
          ])
        }
      end

      def synth_line(container, seed, idx)
        templates = [
          [ :info,  %(Started GET "/articles/hello-world" for 10.0.0.4) ],
          [ :info,  "Processing by ArticlesController#show as HTML" ],
          [ :info,  "  Rendered articles/show.html.erb (Duration: 18.2ms)" ],
          [ :info,  "Completed 200 OK in 31ms (Views: 18.4ms | DB: 6.1ms)" ],
          [ :warn,  "Slow query (612ms): SELECT * FROM comments WHERE article_id = $1" ],
          [ :info,  "[ActiveJob] Enqueued PublishJob (Job ID: 9f2c) to SolidQueue" ],
          [ :debug, "Cache read: views/articles/42-20240617 (hit)" ],
          [ :error, "Net::ReadTimeout connecting to https://api.unsplash.com (retrying 1/3)" ],
          [ :info,  "Healthcheck OK — GET /up 200 in 4ms" ]
        ]
        level, message = templates[idx % templates.size]
        t = (Time.current - (templates.size - idx).seconds)
        { time: t.strftime("%H:%M:%S.%L"), level: level.to_s, message: message }
      end
    end
  end
end
