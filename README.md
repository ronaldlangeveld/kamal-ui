# kamal·ui

A self-hosted Rails app for **monitoring and controlling** the apps, accessories,
and proxy you deploy to a single VPS with [Kamal](https://kamal-deploy.org).
Agentless: it reads runtime state from the **Docker Engine API** (via a
socket-proxy) and reconstructs Kamal's model from container labels. See
[`PLAN.md`](PLAN.md) for scope/architecture and [`DESIGN.md`](DESIGN.md) for the
design system.

## Getting started

Requires Ruby (see [`.ruby-version`](.ruby-version)) and Bundler. **No Docker
needed to run locally** — the default `KAMAL_UI_DOCKER_BACKEND=fake` serves
realistic sample data (services `blog` + `api`, accessories, a proxy, domains,
synthetic logs) so the app boots and demos with zero Docker present.

```bash
bundle install
bin/rails db:prepare
```

### Create your account

There is **no public signup** — by design, since this is a private ops tool.
It's single-admin, created from env vars. The setup task is **idempotent**:
re-running it with the same email just resets that account's password.

```bash
ADMIN_EMAIL=you@example.com ADMIN_PASSWORD='a-strong-password' bin/rails kamal_ui:setup
```

Equivalent alternatives — seeds (`ADMIN_EMAIL=… ADMIN_PASSWORD=… bin/rails db:seed`)
or the console (`User.create!(email_address: "you@example.com", password: "…")`).

> Email is normalized (trimmed + lowercased), so sign-in is case-insensitive.
> There is **no enforced minimum password length** — choose a strong one.

### Run it

```bash
bin/rails server
```

Open <http://localhost:3000> and sign in. Root redirects to the login page when
you're signed out.

| Screen | URL |
|--------|-----|
| Login | `/session/new` |
| Dashboard (home) | `/` |
| App detail | `/apps/blog`, `/apps/api` |
| Domains | `/domains` |
| Activity (audit log) | `/activity` |

Lifecycle buttons (start/stop/restart) on the app detail and proxy enqueue a
`ContainerActionJob`, mutate the Fake backend's in-memory state, write an
`ActionLog`, and show a toast — visible on the Activity page.

### Resource metrics

`MetricsCollectionJob` samples each running container's CPU/memory into
`metric_samples` every 30s (Solid Queue recurring; see `config/recurring.yml`)
and prunes rows older than 30 days. The dashboard/app-detail **Usage** column
reads the latest sample (no live Docker call on render), and the app-detail
**Resources** section charts per-service CPU% and Memory over time (Chart.js,
vendored locally — no CDN), with a 1h–30d range selector.

To see charts and Usage data immediately in dev without waiting for the job,
backfill ~6h of synthetic samples for the Fake backend (idempotent):

```bash
bin/rails kamal_ui:demo_metrics
```

You can also trigger one real collection by hand with
`bin/rails runner 'MetricsCollectionJob.perform_now'`.

## Tests

```bash
bin/rails test
```

Covers `ContainerMapper` (Docker JSON → topology) and `ProxyStateParser` against
JSON fixtures, `User`/auth, the dashboard auth gate + render, and the lifecycle
job/`ActionLog` flow.

## Deploying (real Docker)

This repo carries **no host-specific or personal data** — every such value in
`config/deploy.yml` is read from a gitignored `.env` at deploy time, so it's safe
to fork and open-source.

### Configure

```bash
cp .env.example .env      # then fill in KAMAL_UI_SERVER, KAMAL_UI_DOMAIN, …
```

`.env` (gitignored) holds non-secret deploy config — server, domain, image,
registry. **Secrets** stay in `.kamal/secrets`: `RAILS_MASTER_KEY` (already wired
to `config/master.key`) and, for a hosted registry only, `KAMAL_REGISTRY_PASSWORD`.
Kamal loads `.env` automatically, and real env vars take precedence (so CI can
inject the same keys without a file).

### Registry: local (default) or hosted

By default `KAMAL_UI_REGISTRY=localhost:5555` uses a **local registry — no
account, no auth.** Kamal runs a private `registry:3` on the machine you deploy
from (bound to `127.0.0.1`) and reverse-tunnels it to the server over SSH, so the
server pulls from its own `localhost:5555`. Start it once:

```bash
bin/kamal registry setup   # starts the local registry (re-run after a reboot)
```

The image is **built on the machine you run `kamal` from**, so use one whose
Docker can build the server's arch (the config targets `amd64`) — running `kamal`
on the VPS itself avoids cross-arch builds entirely.

To use a **hosted registry** instead (GHCR, Docker Hub, …), set `KAMAL_UI_REGISTRY`
+ `KAMAL_UI_REGISTRY_USERNAME` in `.env` and put the token in `.kamal/secrets` as
`KAMAL_REGISTRY_PASSWORD`. (No `registry setup` step needed.)

### Deploy

```bash
bin/kamal setup        # first time (bootstraps Docker + boots accessories)
bin/kamal deploy       # subsequent deploys
```

### How it talks to Docker

The `Local` backend (preset via `KAMAL_UI_DOCKER_BACKEND=local` in `deploy.yml`)
speaks plain HTTP to a `tecnativa/docker-socket-proxy` accessory, so the
root-equivalent `docker.sock` is never mounted into the app. The proxy uses a
tight allowlist — `CONTAINERS` (read), `POST` (write verbs: start/stop/restart
**and** container removal via `DELETE`), and `EXEC` — and the Domains page reads a
read-only mount of the `kamal-proxy-config` volume. See [`PLAN.md` §6a](PLAN.md).

tecnativa's flags gate whole API *sections* by HTTP verb, not per-endpoint, so
`POST=1` is what actually grants every write (the bare `START`/`STOP` vars we
used before were ignored — the real per-action vars are `ALLOW_START` /
`ALLOW_STOP` / `ALLOW_RESTARTS`). Full container management is therefore enabled:
**removal** (force `DELETE`, never with `v`, so volumes are never deleted) lets you
clean up retained old versions and dead containers from the app-detail page.

`EXEC=1` is enabled **solely** so kamal-ui can run `kamal-proxy remove <service>`
to clear an **orphaned** proxy route — a route whose project is gone, so `kamal`
can no longer tear it down. Be aware `EXEC` lets the dashboard exec into **any**
container on the host (a broad blast radius); that is the price of route removal.
Route removal is **gated to orphaned routes**: the server recomputes orphan status
(no container's name prefixes the route's service) on every request and rejects
(`422`) if any container still backs the service, so a live route can never be
removed via a crafted request. Removals require **typing the exact name** to
confirm in the UI.

### Create your admin

After the first deploy, create the single admin **inside the running container**.
Either interactively via the console:

```bash
bin/kamal console
# User.create!(email_address: "you@example.com", password: "a-strong-password")
```

…or the setup task in one shot. Put the command **before** `-e` (otherwise Thor's
hash option swallows the colon in `kamal_ui:setup`). The `-e` values become
`--env` on `docker exec` and are **not** written to Kamal's audit log:

```bash
bin/kamal app exec --reuse "bin/rails kamal_ui:setup" \
  -e ADMIN_EMAIL:you@example.com ADMIN_PASSWORD:'a-strong-password'
```

Then sign in at `https://<your-domain>/session/new`. The task is idempotent —
re-run it to reset the password.

> TLS on the Domains page reflects *configuration* (mode), not live cert status.
