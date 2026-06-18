# frozen_string_literal: true

# The single seam between kamal-ui and the runtime. Controllers and jobs talk
# only to a DockerClient — never to Docker directly. Two backends ship:
#
#   * DockerClient::Fake  — in-memory sample data; the default in dev/test so the
#                           app boots and demos with no Docker present.
#   * DockerClient::Local — plain HTTP to the Docker Engine API via a socket-proxy.
#
# Selected by ENV["KAMAL_UI_DOCKER_BACKEND"] ("fake" | "local"); see
# config/initializers/docker_client.rb.
class DockerClient
  class Error < StandardError; end

  class << self
    attr_writer :backend

    def backend
      @backend ||= ENV.fetch("KAMAL_UI_DOCKER_BACKEND", "fake").to_sym
    end

    # A fresh instance per request/job. Fake keeps a process-wide store so that
    # in-memory mutations (start!/stop!/restart!) persist across requests.
    def build
      case backend
      when :local then Local.new
      when :fake  then Fake.new
      else raise Error, "unknown docker backend: #{backend.inspect}"
      end
    end
  end

  # ---- Interface (subclasses implement) -------------------------------------

  # @return [Array<Topology::App>]
  def apps           = raise NotImplementedError
  # @return [Array<Topology::Accessory>]
  def accessories    = raise NotImplementedError
  # @return [Topology::Container, nil] the kamal-proxy container
  def proxy          = raise NotImplementedError
  # @return [Array<Topology::Domain>]
  def domains        = raise NotImplementedError
  # @return [Topology::Container, nil]
  def container(_id) = raise NotImplementedError

  # @return [Array<Hash>] { time:, level:, message: }
  def logs(_container, tail: 200, since: nil) = raise NotImplementedError

  # kamal-proxy's per-request access log, parsed from its container stdout.
  # @return [Array<Hash>] request hashes (see ProxyRequestParser), NEWEST FIRST
  def proxy_request_log(tail: 200) = raise NotImplementedError

  def start!(_container)   = raise NotImplementedError
  def stop!(_container)    = raise NotImplementedError
  def restart!(_container) = raise NotImplementedError

  # Remove a container from the host (force, so running ones go too). Used to
  # clean up retained old versions and dead containers. Never removes volumes.
  def remove!(_container) = raise NotImplementedError

  # Remove an orphaned kamal-proxy route by its service name (the kamal-proxy
  # state `service`, e.g. "pixelglass-web"). Runs `kamal-proxy remove <service>`
  # inside the kamal-proxy container via the Docker exec API.
  def remove_route!(_service) = raise NotImplementedError

  # @return [Array<String>] the `service` label of every container (any status,
  # incl. exited). Used to detect orphaned routes: a route is orphaned when no
  # container carries its exact service. Matching the label (not a name prefix)
  # keeps sibling services like "app" and "app-staging" distinct.
  def container_services = raise NotImplementedError

  # @return [Array<String>] short_name of every container (any status, incl.
  # exited) — the full container inventory.
  def container_names = raise NotImplementedError

  # @return [Boolean] backend reachable? (used by health checks)
  def healthy? = raise NotImplementedError

  # Env vars for a container, as [[key, value, secret?], …] with secrets masked.
  def env(_id) = []

  # Live resource usage for a single container.
  # @return [Hash, nil] { cpu_pct:, mem_bytes:, mem_limit:, mem_pct: } or nil
  #   when unavailable (subclasses implement; must never raise).
  def stats(_container_or_id) = raise NotImplementedError

  # Fetch stats for many containers at once, in parallel. Only *running*
  # containers are queried (stats on a stopped container is meaningless and
  # slow). A single failed call yields nil for that id — the batch never raises.
  #
  # @return [Hash{String=>Hash}] container id → stats hash (running only)
  STATS_POOL_SIZE = 8
  def stats_for(containers)
    running = Array(containers).select { |c| c.respond_to?(:running?) ? c.running? : true }
    return {} if running.empty?

    queue   = Queue.new
    running.each { |c| queue << c }
    results = {}
    mutex   = Mutex.new

    workers = Array.new([ STATS_POOL_SIZE, running.size ].min) do
      Thread.new do
        loop do
          container = begin
            queue.pop(true)
          rescue ThreadError
            break
          end
          result = begin
            stats(container)
          rescue StandardError
            nil
          end
          id = container.respond_to?(:id) ? container.id : container
          mutex.synchronize { results[id] = result }
        end
      end
    end
    workers.each(&:join)
    results
  end
end
