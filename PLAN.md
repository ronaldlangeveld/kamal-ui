# kamal-ui — Build Plan

## 1. What it is

**kamal-ui** is a self-hosted Rails app that gives you a clean web UI to **monitor and
control** the apps and accessories you deploy to a single VPS with
[Kamal](https://kamal-deploy.org). See every container's status/health/version at a
glance, tail live logs, start/stop/restart things, and inspect the domains
`kamal-proxy` is routing — all behind a login, over TLS, from your browser.

**The core architectural insight:** Kamal has **no daemon, no API, and no database**.
Every bit of runtime state lives in **Docker on the server**. So kamal-ui's data source
is the **Docker Engine API**, *not* the kamal CLI (whose read commands are just
ANSI-wrapped text over `docker ps/inspect/logs` and emit no JSON). We read containers
from the socket and reconstruct Kamal's model by grouping on the labels Kamal writes
(`service`, `role`, `destination`). Domains come from the `kamal-proxy` state file. This
makes us **agentless**: nothing to install on managed apps, no project source dirs, no
SSH (in v1).

## 2. v1 Scope

**In:**
- Read-only **monitoring**: apps → roles → containers; status, health, version (sha),
  image, uptime, ports; accessories; proxy.
- **Live logs** per container (streamed to the browser).
- **Lifecycle control**: start / stop / restart on app containers *and* accessories;
  restart the proxy. (Docker API calls — no Kamal deploy lock involved.)
- **Domains** view: hosts, path prefixes, targets, TLS mode, pause/run state.
- Single-admin **auth** (Rails 8 built-in) and an **audit log** of every action.
- A **Fake DockerClient backend** so the app runs and demos with zero Docker present.

**Out (deferred to a future tier):**
- ❌ Deploys, builds, rollbacks, redeploys, image promotion (the `kamal deploy` family).
- ❌ Editing env/secrets/config or `deploy.yml`.
- ❌ Multi-server / multi-VPS, SSH transport (designed-for, not built — see P5).
- ❌ Multi-user / RBAC / teams (single admin only).
- ❌ Editing domains, issuing certs, or changing proxy routing.
- ❌ Metrics/alerting/historical graphs (point-in-time state only in v1).

## 3. Architecture

```
                            VPS (single host)
  ┌──────────────────────────────────────────────────────────────────────────┐
  │                                                                            │
  │   ┌──────────────┐    :443/TLS     ┌───────────────────────────────────┐  │
  │   │ kamal-proxy  │ ───────────────▶│ kamal-ui (Rails 8.1 / Puma)       │  │
  │   │ (TLS term,   │   HTTP upstream  │                                   │  │
 ─┼──▶│  routing,    │                  │  Controllers ── DockerClient ─┐   │  │
br │   │  ACME certs) │                  │  Turbo/Cable     (abstraction)│   │  │
ow │   └──────┬───────┘                 │  SolidQueue Jobs              │   │  │
ser│          │                         │      │  Local backend  Fake  │   │  │
  │          │ reads (RO mount)         │      └──────────┬───── backend│   │  │
  │   ┌───────▼────────────┐            └─────────────────┼────────────┘   │  │
  │   │ volume:            │                               │ HTTP           │  │
  │   │ kamal-proxy-config │◀── RO mount into ui ──────────┤                │  │
  │   │  kamal-proxy.state │     (/proxy-config)           ▼                │  │
  │   └────────────────────┘            ┌──────────────────────────────┐    │  │
  │                                     │ docker-socket-proxy          │    │  │
  │                                     │ (scoped allowlist: containers│    │  │
  │                                     │  read + start/stop/restart)  │    │  │
  │                                     └───────────────┬──────────────┘    │  │
  │                                                     │ unix socket       │  │
  │                                            ┌────────▼─────────┐         │  │
  │                                            │ /var/run/docker.sock       │  │
  │                                            └──────────────────┘         │  │
  └──────────────────────────────────────────────────────────────────────────┘
```

- **DockerClient** is the single seam. v1 ships a **Local** backend (talks to the
  docker-socket-proxy over HTTP) and a **Fake** backend (in-memory sample data). An
  **SSH** backend is the future extension point — no controller/job code should call
  Docker directly.
- The `kamal-proxy-config` named volume is mounted **read-only** into the ui container;
  we parse `kamal-proxy.state` for the Domains page. (Fallback / cross-check:
  `docker exec kamal-proxy kamal-proxy list`, text only.)
- **SolidQueue** jobs do the polling + log-streaming; **Solid Cable** pushes updates to
  Turbo Streams. No node/webpack — Propshaft + importmap + Stimulus.

## 4. Shared Data Model (canonical — use these names everywhere)

These are **read models** (PORO/value objects hydrated from Docker), except `User` and
`ActionLog` which are persisted ActiveRecord rows.

- **`KamalApp`** — `service`, `destination`, `roles[]`
- **`Role`** — `name` (web/job/…), `containers[]`
- **`Container`** — `id`, `name`, `short_name`, `status` (running/exited/restarting),
  `health` (healthy/unhealthy/starting/none), `version` (sha), `image`, `started_at`,
  `uptime`, `ports[]`, `role`, `service`, `kind` (app/accessory/proxy)
- **`Accessory`** — `name`, `service`, `container`
- **`Domain`** — `host`, `service`, `path_prefix`, `target`, `tls` (mode),
  `state` (running/paused/stopped)
- **`User`** *(DB)* — single admin, Rails 8 `has_secure_password` auth.
- **`ActionLog`** *(DB)* — `who`, `what` (target container/service), `action`
  (start/stop/restart), `result` (ok/error + message), `created_at`.

**Identity rules (verified from Kamal source):**
- Group containers into apps by labels: `service` + `destination`, split into roles by
  `role`.
- Deployed **version** is **not a label** — parse it from the container **name**
  (`<service>-<role>-<dest>-<sha>`) and/or the `KAMAL_VERSION` env var.
- **Accessories** are containers labeled `service=<service>-<name>`, have no `role`, are
  not proxied, and are not redeployed on deploy → `kind: accessory`.
- The proxy is the fixed container named **`kamal-proxy`** → `kind: proxy`.

## 5. Screens

| Screen | Purpose |
|---|---|
| **Login** | Single-admin auth wall; everything else requires a session. |
| **Dashboard** | All apps grouped by service/destination → roles → container counts, with status/health/version rollups; proxy + accessories summary. The home view. |
| **App detail** | One app: every role + container with full attributes, live log tail, and lifecycle action buttons. |
| **Domains** | Hosts/path-prefixes from `kamal-proxy.state` → target, TLS mode, run/paused state. Read-only. |
| **Activity (Audit) log** | Reverse-chron `ActionLog`: who did what to which target, and the result. |

## 6. Security Model

- **The Docker socket is root-equivalent.** kamal-ui never mounts `docker.sock`
  directly. It talks only to a **docker-socket-proxy** with a tight allowlist:
  `CONTAINERS=1` (read/list/inspect/logs), `POST=1` (the write verbs:
  **start/stop/restart** and container **removal** via `DELETE`, force but never
  with `v` so volumes are never deleted), and `EXEC=1` (enabled **solely** to run
  `kamal-proxy remove <service>` for orphaned routes). Everything else stays at
  `0` (no `IMAGES`, `VOLUMES` write, `CONTAINERS_CREATE`, `INFO` beyond needs). The
  proxy is the blast-radius cap. `EXEC` is the one broad grant — it lets the
  dashboard exec into any container — so it exists only for route removal.
- **Orphaned-route removal is gated server-side.** A kamal-proxy route is
  *orphaned* when no container (running or exited) has a name prefixing the route's
  `service`. The controller **recomputes** this on every request from the live
  container list and rejects (`422`) if any container backs the service — a live
  route is impossible to remove via a crafted request, regardless of the UI.
- **Auth wall:** all routes except `/up` require a logged-in admin (Rails 8 session
  auth). One user, set at install.
- **TLS** is terminated by `kamal-proxy` (ACME/Let's Encrypt); enable `assume_ssl` +
  `force_ssl` in production so the app only speaks HTTPS to the world.
- **Read-only by default.** Lifecycle actions are explicit POSTs, require a **confirm**
  step in the UI, and are **always written to `ActionLog`** (who/what/action/result).
- The `kamal-proxy-config` mount is **read-only**; we never write proxy state.
- CSRF on all mutating routes; no action is reachable via GET.

### 6a. docker-socket-proxy allowlist (implemented in `config/deploy.yml`)

kamal-ui talks to a `tecnativa/docker-socket-proxy` accessory over TCP, never to
`docker.sock`. The proxy is configured with the **minimum** flags required:

| Flag | Value | Grants |
|------|-------|--------|
| `CONTAINERS` | `1` | `GET /containers/json`, `/containers/{id}/json` (inspect), `/containers/{id}/logs` |
| `POST` | `1` | enables all write verbs on allowed sections: `start`/`stop`/`restart` **and** `DELETE /containers/{id}` (remove) |
| `EXEC` | `1` | enables `POST /containers/{id}/exec` — **only** for `kamal-proxy remove <service>` |

> tecnativa's flags gate whole API *sections* by HTTP verb, not per-endpoint. The
> bare `START`/`STOP` vars we used before were **ignored** (the real per-action
> vars are `ALLOW_START`/`ALLOW_STOP`/`ALLOW_RESTARTS`), so `POST=1` is what grants
> every write — including container removal via `DELETE`.

**Everything else is left at the default `0`** — no `IMAGES`, `BUILD`, `COMMIT`,
`VOLUMES`, `NETWORKS`, `CONTAINERS_CREATE`, `INFO`, or Swarm. The `docker.sock` is
mounted **read-only** into the proxy. Removal uses force `DELETE` but never passes
`v`, so **volumes are never deleted**. `EXEC=1` is the one broad grant (it lets the
dashboard exec into any container) and exists **solely** so kamal-ui can clear
orphaned proxy routes; route removal is gated server-side to orphaned routes only.
The `kamal-proxy-config` volume is mounted **read-only** into kamal-ui for the
Domains page.

Backend selection is one env var: `KAMAL_UI_DOCKER_BACKEND=local` (with
`DOCKER_HOST` pointing at the proxy) in production; `fake` (default) everywhere
else so the app boots and demos with no Docker present.

## 7. Phased Roadmap (with acceptance criteria)

### P0 — Foundation
Auth + the DockerClient seam + Fake backend + health.
**Done when:** admin can log in/out; `DockerClient` interface exists with **Local** and
**Fake** backends selectable by env; with the Fake backend the app boots and renders
**realistic sample data** (multiple apps, roles, accessories, a proxy, domains) **with no
Docker daemon present**; `/up` is green; backend choice is one env var.

### P1 — Read-only Dashboard
**Done when:** Dashboard lists all apps grouped service→destination→role with correct
status/health/version (version parsed from container name), plus accessories and proxy.
Auto-refreshes via Turbo/Cable polling. Works identically on Fake and Local backends.

### P2 — App detail + live logs
**Done when:** App detail shows every container's full attributes; a live **log tail**
streams to the browser (started/stopped cleanly, framed correctly, bounded buffer).
Fake backend produces synthetic log lines.

### P3 — Lifecycle controls + ActionLog
**Done when:** start/stop/restart on app containers and accessories, and restart proxy,
all work via the socket-proxy; each action is **confirmed**, runs through a job, returns
a clear success/error, and writes an `ActionLog` row visible on the Activity screen.
Fake backend mutates in-memory state so the flow is demoable offline.

### P4 — Domains page
**Done when:** Domains screen parses `kamal-proxy.state` from the RO mount and lists
host/path-prefix/target/TLS-mode/state; degrades gracefully if the file/volume is
absent (empty state + explanation). Caveats surfaced in UI copy (see Risks).

### P5 — Future (out of v1)
Deploy/rollback tier (needs the kamal lock + image registry), **SSH DockerClient
backend** for multi-server, metrics/history, multi-user/RBAC.

## 8. Ticket Checklist (P0–P4)

### P0
- [ ] Add `bcrypt`; generate `User` model with `has_secure_password` (single admin).
- [ ] Sessions controller + login/logout; `require_authentication` before_action on all
      controllers except health.
- [ ] Seed/setup task to create the first admin (env or `bin/rails kamal_ui:setup`).
- [ ] Define `DockerClient` interface: `apps`, `containers`, `logs(id)`,
      `start/stop/restart(id)`, `proxy_state`.
- [ ] Implement **Fake backend** with realistic fixtures (2–3 apps, web+job roles,
      db+redis accessories, proxy, domains, synthetic logs).
- [ ] Implement **Local backend** (HTTP to docker-socket-proxy; container list/inspect).
- [ ] Backend selection via env (`DOCKER_BACKEND=fake|local`) in an initializer.
- [ ] Container → model mapping: labels→app/role, name→version, kind detection.
- [ ] `/up` health check verifies backend reachability (degrades, doesn't 500 on Fake).
- [ ] Base layout, vanilla CSS, nav shell, Stimulus wired via importmap.

### P1
- [ ] `DashboardController#index`; query `DockerClient.apps`.
- [ ] App/Role/Container/Accessory/Proxy partials with status/health/version badges.
- [ ] Polling job + Turbo Stream broadcast (Solid Cable) to refresh dashboard.
- [ ] Empty/error states (no apps, backend unreachable).

### P2
- [ ] `AppsController#show`; full container attribute table.
- [ ] Log-streaming job: tail container logs, frame lines, broadcast over Cable.
- [ ] Stimulus controller to start/stop the stream and cap the on-screen buffer.
- [ ] Fake backend emits synthetic log lines on an interval.

### P3
- [ ] `ContainerActionsController` (POST start/stop/restart) → enqueues job.
- [ ] Lifecycle job calls DockerClient, captures result.
- [ ] `ActionLog` model + migration; write a row per action.
- [ ] Confirm dialog (Stimulus) before any mutating action; CSRF verified.
- [ ] `ActivityController#index` (reverse-chron ActionLog).
- [ ] Proxy restart action.

### P4
- [ ] Mount `kamal-proxy-config` RO into the ui container (deploy.yml volumes).
- [ ] `proxy_state` parser: read `kamal-proxy.state` JSON → `Domain` list.
- [ ] `DomainsController#index` + view (host/path/target/TLS/state).
- [ ] Graceful empty state when volume/file missing; surface TLS/health caveats in copy.

## 9. Risks & Mitigations

| Risk | Mitigation |
|---|---|
| **Docker socket = root.** Direct mount would let a UI bug own the host. | Never mount the socket; go through **docker-socket-proxy** with a minimal allowlist (containers read + start/stop/restart only). |
| **Log stream framing.** Docker's stream multiplexes stdout/stderr with an 8-byte header; naive reads corrupt output. | Use a proper demux in the Local backend; bound the buffer; clean stream teardown on disconnect. Test against a real container in CI. |
| **Polling churn.** Per-client polling + Cable can hammer the socket and the browser. | One server-side polling job broadcasting to all clients; sane interval (e.g. 3–5s); diff-friendly Turbo updates; pause when no subscribers. |
| **Proxy state caveats.** `kamal-proxy.state` holds TLS *config*, not live cert-issuance status; health resets to healthy on proxy restart; file may lag. | Label the Domains page as config-derived; show TLS *mode*, not "valid cert"; note staleness; optional cross-check via `kamal-proxy list`. |
| **Version is name-derived, not labeled.** Naming drift across Kamal versions could break parsing. | Centralize parsing in the mapping layer; fall back to `KAMAL_VERSION` env from inspect; tolerate unparseable → show short id. |
| **Socket-proxy too permissive by mistake.** | Pin the exact allowlist in the deploy config; document it; brakeman/CI guard that we never call disallowed endpoints. |
