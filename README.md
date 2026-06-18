<div align="center">

<img src="app/assets/images/logo/logo.png" alt="kamal·ui logo" height="104">

# kamal·ui

**A calm, self-hosted control panel for everything you ship with [Kamal](https://kamal-deploy.org).**

Monitor your apps, accessories, and proxy on a single VPS — reading live state
straight from the Docker Engine API. No agent to install. No source of truth but
Docker itself.

<em>Built by <a href="https://ronaldlangeveld.com">Ronald Langeveld</a> — available for hire.</em>

<p>
  <img alt="Status: beta" src="https://img.shields.io/badge/status-beta-F59E0B">
  <img alt="Rails" src="https://img.shields.io/badge/Rails-8.1-CC0000?logo=rubyonrails&logoColor=white">
  <img alt="Ruby" src="https://img.shields.io/badge/Ruby-4.0-CC342D?logo=ruby&logoColor=white">
  <img alt="Built for Kamal" src="https://img.shields.io/badge/built%20for-Kamal-2DD4BF">
  <img alt="Agentless" src="https://img.shields.io/badge/agentless-Docker%20Engine%20API-14B8A6">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-0EA5A4">
</p>

<br>

<img src="screenshots/dashboard.png" alt="kamal·ui dashboard" width="100%">

</div>

> [!WARNING]
> **kamal·ui is in early beta.** It's a young, single-maintainer project under
> active development — expect rough edges, bugs, and breaking changes between
> releases, and **no upgrade guarantees yet**. It performs real, destructive
> actions on your containers (stop / remove / route removal), so try it on a
> non-critical host first and keep backups. Please don't treat it as
> battle-tested production software just yet. That said — it's genuinely useful
> today, and [bug reports and feedback](https://github.com/ronaldlangeveld/kamal-ui/issues) are hugely welcome. 🌿

## What is kamal·ui?

Kamal is wonderful for *deploying* to a single server — but once your apps are
running, the only window into them is `kamal app logs`, `docker ps`, and ssh.

**kamal·ui** is that missing window: a small, self-hosted Rails app that gives
your whole single-VPS fleet a warm, glanceable home. It reads runtime state from
the **Docker Engine API** (via a locked-down socket-proxy) and reconstructs
Kamal's model — services → roles → containers, accessories, the proxy, and the
routing table — entirely from container labels. Nothing is duplicated; Docker
stays the source of truth.

It runs happily on the same box it watches, and it boots with realistic sample
data so you can try the whole thing **without Docker at all**.

## ✨ Features

- 🟢 **Fleet at a glance** — overall health, running counts, and per-container CPU & memory for the last 30 minutes, the moment you land.
- 🧩 **Services → roles → containers** — Kamal's topology rebuilt from labels, with retained old versions collapsed into a tidy count.
- 🌐 **Domains & routing** — the live kamal-proxy routing table, TLS mode per host, and one-click cleanup of **orphaned** routes.
- 📈 **Resource history** — CPU and memory sampled every 30s and charted per service (1h → 30d), all stored locally. No external metrics service.
- 🪵 **Live logs & requests** — tail any container's logs, and watch the kamal-proxy access log parsed and color-coded by status.
- 🕹️ **Lifecycle controls** — start, stop, restart, and remove containers, each behind a type-to-confirm gate and written to an audit trail.
- 🧾 **Activity log** — every action you take through the UI, recorded with who and when.
- 🔒 **Agentless & locked down** — talks to Docker through a read-mostly socket-proxy allowlist; the root-equivalent host socket is never mounted into the app.
- 🎨 **Warm, responsive UI** — a calm cream + teal design system, light & dark, comfortable on desktop and phone alike.
- 🐳 **Zero-Docker demo** — ships with a fake backend of realistic data so the app runs and demos instantly.

## 📸 A quick tour

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="screenshots/domains.png" alt="Domains — the kamal-proxy routing table" width="100%"><br>
      <sub><b>Domains.</b> The kamal-proxy routing table — hosts, targets, TLS mode, and removal of orphaned routes.</sub>
    </td>
    <td width="50%" valign="top">
      <img src="screenshots/requests.png" alt="Requests — live kamal-proxy access log" width="100%"><br>
      <sub><b>Requests.</b> The live kamal-proxy access log, parsed and color-coded by status code.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="screenshots/service.png" alt="Service detail — containers, lifecycle, and metrics" width="100%"><br>
      <sub><b>Service detail.</b> Current replicas, lifecycle actions, and CPU/memory history per service.</sub>
    </td>
    <td width="50%" valign="top">
      <img src="screenshots/dashboard.png" alt="Dashboard — fleet overview" width="100%"><br>
      <sub><b>Dashboard.</b> Fleet health, live resource usage, and every service grouped by role.</sub>
    </td>
  </tr>
</table>

> The screenshots above are from a live host with the domains and registry paths
> pixelated — the real service names are left intact, because yes, it's running
> in production. 🌿

## 🚀 Quick start (no Docker needed)

You can run the full app locally with **zero Docker present**. The default
`KAMAL_UI_DOCKER_BACKEND=fake` serves realistic sample data — services,
accessories, a proxy, domains, and synthetic logs — so everything renders.

Requires Ruby (see [`.ruby-version`](.ruby-version)) and Bundler.

```bash
bundle install
bin/rails db:prepare

# Create the single admin (idempotent — re-run to reset the password)
ADMIN_EMAIL=you@example.com ADMIN_PASSWORD='a-strong-password' bin/rails kamal_ui:setup

# Optional: backfill ~6h of metrics so the charts have data immediately
bin/rails kamal_ui:demo_metrics

bin/rails server
```

Open <http://localhost:3000> and sign in.

| Screen | URL |
|--------|-----|
| Login | `/session/new` |
| Dashboard (home) | `/` |
| Service detail | `/apps/blog`, `/apps/api` |
| Domains | `/domains` |
| Requests | `/requests` |
| Activity (audit log) | `/activity` |

> 🔑 **No public signup, by design** — this is a private ops tool, single-admin,
> created from env vars. Email is normalized (trimmed + lowercased) so sign-in is
> case-insensitive, and there's **no enforced minimum password length** — pick a
> strong one.

## 🛳️ Deploy to your server

kamal·ui carries **no host-specific or personal data** — every such value lives
in a gitignored `.env`, read at deploy time, so the repo is safe to fork and
open-source. It's deployed with Kamal itself.

**1. Configure**

```bash
cp .env.example .env      # fill in KAMAL_UI_SERVER, KAMAL_UI_DOMAIN, …
```

`.env` (gitignored) holds non-secret deploy config. **Secrets** stay in
`.kamal/secrets`: `RAILS_MASTER_KEY` (already wired to `config/master.key`) and,
for a hosted registry only, `KAMAL_REGISTRY_PASSWORD`.

**2. Pick a registry** — local (default) or hosted

<details>
<summary><b>Local registry (default — no account, no auth)</b></summary>

<br>

`KAMAL_UI_REGISTRY=localhost:5555` runs a private `registry:3` on the machine you
deploy *from* (bound to `127.0.0.1`) and reverse-tunnels it to the server over
SSH, so the server pulls from its own `localhost:5555`. Start it once:

```bash
bin/kamal registry setup   # re-run after a reboot
```

The image is **built on the machine you run `kamal` from**, so use one whose
Docker can build the server's arch (the config targets `amd64`) — running `kamal`
on the VPS itself avoids cross-arch builds entirely.

</details>

<details>
<summary><b>Hosted registry (GHCR, Docker Hub, …)</b></summary>

<br>

Set `KAMAL_UI_REGISTRY` + `KAMAL_UI_REGISTRY_USERNAME` in `.env` and put the token
in `.kamal/secrets` as `KAMAL_REGISTRY_PASSWORD`. No `registry setup` step needed.

</details>

**3. Deploy**

```bash
bin/kamal setup        # first time — bootstraps Docker + boots accessories
bin/kamal deploy       # subsequent deploys
```

**4. Create your admin** — inside the running container

```bash
bin/kamal app exec --reuse "bin/rails kamal_ui:setup" \
  -e ADMIN_EMAIL:you@example.com ADMIN_PASSWORD:'a-strong-password'
```

> Put the command **before** `-e` (otherwise Thor swallows the colon in
> `kamal_ui:setup`). The `-e` values become `--env` on `docker exec` and are
> **not** written to Kamal's audit log.

Then sign in at `https://<your-domain>/session/new`.

## 🔒 Security model

kamal·ui is **agentless** and deliberately constrained. It never mounts the
root-equivalent `docker.sock` into the app — instead the `Local` backend speaks
plain HTTP to a [`tecnativa/docker-socket-proxy`](https://github.com/Tecnativa/docker-socket-proxy)
accessory with a tight allowlist, and the Domains page reads a **read-only** mount
of the `kamal-proxy-config` volume.

<details>
<summary><b>What the proxy actually allows (and why)</b></summary>

<br>

- **`CONTAINERS` (read)** + **`POST` (write)** — `POST=1` gates whole API
  *sections* by HTTP verb, which is what grants the lifecycle writes:
  start / stop / restart **and** container removal via `DELETE` (always *without*
  `v`, so volumes are never deleted — letting you clean up retained old versions
  and dead containers safely).
- **`EXEC`** — enabled **solely** so kamal·ui can run `kamal-proxy remove <service>`
  to clear an **orphaned** route (one whose project is gone, so `kamal` can no
  longer tear it down). Be aware `EXEC` lets the dashboard exec into *any*
  container on the host — a broad blast radius, and the price of route removal.

**Route removal is gated to orphaned routes:** the server recomputes orphan
status on every request — a route is removable only when *no live container*
backs its service (drained `_replaced_` leftovers don't count) — and rejects
(`422`) anything still backed, so a live route can never be removed via a crafted
request. Destructive actions also require **typing the exact name** to confirm.

</details>

> TLS on the Domains page reflects *configuration* (the mode), not live
> certificate status.

## 📈 How metrics work

`MetricsCollectionJob` samples each running container's CPU/memory into
`metric_samples` every 30s (Solid Queue recurring; see
[`config/recurring.yml`](config/recurring.yml)) and prunes rows older than 30
days. The **Usage** columns read the latest sample (no live Docker call on
render), and the charts aggregate per service over time — Chart.js, **vendored
locally, no CDN**. Trigger one collection by hand with:

```bash
bin/rails runner 'MetricsCollectionJob.perform_now'
```

## 🧪 Development & tests

```bash
bin/rails test
```

The suite covers `ContainerMapper` (Docker JSON → topology) and `ProxyStateParser`
against JSON fixtures, `User`/auth, the dashboard auth gate + render, the
lifecycle job / `ActionLog` flow, and the metrics/orphaned-route logic.

For the architecture and scope, see [`PLAN.md`](PLAN.md); for the design system
(tokens, components, the cream + teal language), see [`DESIGN.md`](DESIGN.md).

## 🤝 Contributing

This is a young, single-maintainer project — issues, ideas, and PRs are very
welcome. A few notes:

- Keep new code in the existing idiom (read the file you're editing first).
- Run `bin/rails test` and `bin/rubocop` before opening a PR — both should be green.
- For UI work, follow the tokens and components in [`DESIGN.md`](DESIGN.md).

## 📄 License

Released under the [MIT License](LICENSE).

## 💚 Built with

[Kamal](https://kamal-deploy.org) · [Rails 8](https://rubyonrails.org) ·
[Hotwire](https://hotwired.dev) (Turbo + Stimulus) · [Propshaft](https://github.com/rails/propshaft) ·
[Solid Queue](https://github.com/rails/solid_queue) · [SQLite](https://www.sqlite.org) ·
[Chart.js](https://www.chartjs.org) · [docker-socket-proxy](https://github.com/Tecnativa/docker-socket-proxy)

<div align="center">
<sub>Made for the calm of a single, well-tended server. 🪷</sub>
</div>
