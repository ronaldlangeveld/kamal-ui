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

## Tests

```bash
bin/rails test
```

Covers `ContainerMapper` (Docker JSON → topology) and `ProxyStateParser` against
JSON fixtures, `User`/auth, the dashboard auth gate + render, and the lifecycle
job/`ActionLog` flow.

## Production (real Docker)

Set `KAMAL_UI_DOCKER_BACKEND=local`. The `Local` backend speaks plain HTTP to a
`tecnativa/docker-socket-proxy` (so the root-equivalent `docker.sock` is never
mounted into the app). `config/deploy.yml` wires the `docker-proxy` accessory
with a tight allowlist (`CONTAINERS`, `START`, `STOP` only), the read-only
`kamal-proxy-config` volume for the Domains page, and the backend env vars. The
allowlist is documented in [`PLAN.md` §6a](PLAN.md).

Bootstrap the admin on the server by putting `ADMIN_EMAIL` / `ADMIN_PASSWORD` in
`.kamal/secrets` (never committed) and running `bin/rails kamal_ui:setup` once
after the first deploy.

> TLS on the Domains page reflects *configuration* (mode), not live cert status.
