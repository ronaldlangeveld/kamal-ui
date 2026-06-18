# kamal·ui — Design System

A warm, friendly, large-and-beautiful visual system for monitoring & controlling
Kamal-deployed apps — Basecamp-style comfort meets a serious ops tool. Cool
**teal** (the lotus mark) on a warm **ivory** canvas, with a warm-charcoal dark
theme. Pure vanilla CSS (custom properties, grid/flex, `:has`, container
queries), rounded system-font stack, **no build step** — Propshaft + importmap
only. Light + dark via `prefers-color-scheme`.

---

## 1. Files

```
app/assets/stylesheets/
  tokens.css        Design tokens (color light+dark, space, type, radius, …)
  base.css          Reset + base element styles + a few generic utilities
  components.css     Reusable component classes (the whole component layer)
  application.css   Doc-only entry note (rules live in the three files above)

app/views/layouts/application.html.erb   App shell (links the 3 stylesheets)
app/views/shared/_topbar.html.erb         Persistent top bar

app/views/components/   Reusable styled partials (the component kit)
  _icon.html.erb            _pill.html.erb          _button.html.erb
  _card.html.erb            _stat.html.erb          _badge.html.erb
  _flash.html.erb           _toast.html.erb         _empty.html.erb
  _nav_item.html.erb        _definition_list.html.erb
  _container_row.html.erb   _service.html.erb       _log_viewer.html.erb

app/views/mockups/   Static, demo-only page mockups (no backend/auth)
  login.html.erb  dashboard.html.erb  app.html.erb  domains.html.erb  activity.html.erb

app/controllers/mockups_controller.rb   Serves mockups with sample Struct data
config/routes.rb                          Demo routes under /mockups (+ root)
```

The three stylesheets are linked **individually** from the layout in cascade
order (`tokens` → `base` → `components`). This avoids relying on Propshaft
resolving `@import` of logical paths and keeps things build-free.

---

## 2. Palette & tokens

Edit `tokens.css` only — everything downstream consumes these variables.

**Warm neutral ramp** `--warm-0 … --warm-950` (ivory → warm charcoal) plus
`--dark-*` charcoals for the dark theme.
**Accent (the teal lotus)** `--teal-50 … --teal-800`; signature is `--teal-500`
(`#12a0a7`), hover `--teal-600`, soft tint `--teal-50` for badges/backgrounds.
`--accent-300` aliases the lighter seafoam for log-info / focus tints.
**Semantic hues** green / amber / red, each `50/500/600/700` — warmed so they
sit intentionally beside the teal rather than reading as default bootstrap.

**Semantic role tokens** (what components actually use — re-mapped in dark mode):

| Surface / text            | Borders            | Status (fg / bg / border)             |
|---------------------------|--------------------|----------------------------------------|
| `--bg`, `--bg-elevated`   | `--border`         | `--ok-fg / --ok-bg / --ok-bd` (green)  |
| `--surface`, `--surface-hover` | `--border-strong` | `--warn-fg / --warn-bg / --warn-bd` (amber) |
| `--bg-inset`, `--bg-sunken` | `--border-faint` | `--bad-fg / --bad-bg / --bad-bd` (red) |
| `--text`, `--text-muted`, `--text-subtle`, `--text-faint` | | `--neutral-fg / --neutral-bg / --neutral-bd` (gray) |
| `--accent`, `--accent-hover`, `--accent-fg`, `--accent-soft` | | terminal: `--term-bg/-text/-dim/-line` |

**Status color mapping** (semantic, used everywhere):
- green = healthy / running / active / ok / up
- amber = starting / warning / restarting / deploying / pending
- red = unhealthy / stopped / failed / error / down
- gray = exited / none / neutral / off / paused

**Scales:** spacing `--space-1…20` (4px base) · radius `--radius-xs…xl, -pill` ·
type `--text-2xs…3xl` + `--font-sans` / `--font-mono` (system stacks) ·
weights / leading / tracking · shadows `--shadow-xs/sm/pop` (deliberately soft) ·
`--ring` (focus) · z-index `--z-*` · motion `--ease`, `--dur*`.

**Dark mode:** a single `@media (prefers-color-scheme: dark)` block re-points the
semantic role tokens. The raw ramps and component CSS are untouched.

**Metrics** use `font-variant-numeric: tabular-nums lining-nums` (class `.tnum`,
plus auto-applied to `.stat__value`, `.cell--num`, `.mono`, `time`).

---

## 3. Status convention (important)

Status is expressed with **one data attribute**, not a class soup:

```html
<span class="pill" data-status="running">…</span>
<span class="dot"  data-status="healthy"></span>
```

`components.css` maps `[data-status="…"]` to the `--_fg/--_bg/--_bd` trio. Any
element that reads those vars (`.pill`, `.dot`, `.badge`, `.feed__icon`,
`.flash`, `.toast`) is themed automatically. To add a status, add one selector.

---

## 4. Components & data contracts

Partials live in `app/views/components/`. Render with locals; the **method
names below are the contract** the Rails engineer wires real objects to. They
match the shared data model exactly.

### Primitives

| Partial | Class(es) | Locals |
|---|---|---|
| `_icon` | inline `<svg>` | `name` (see set in file), `size` |
| `_pill` | `.pill` `.pill__dot` | `status` (req), `label` |
| `_button` | `.btn` `.btn--primary/--danger/--ghost/--sm/--icon/--block` | `label` (req), `variant`, `href`, `size`, `icon` (svg html), `type`, `block` |
| `_badge` | `.badge` `.badge--accent/--plain` | `label` (req), `variant` \| `status`, `icon` |
| `_stat` | `.stat` `.stat__label/__value/__unit/__meta` | `label`, `value` (req), `unit`, `meta`, `status` |
| `_card` | `.card` `.card__head/__title/__body` | `title`, `flush`, `actions`; **block = body** |
| `_nav_item` | `.nav-item` | `label`, `href` (req), `active`, `icon`, `count` |
| `_empty` | `.empty` | `title` (req), `desc`, `icon`; block = actions |
| `_flash` | `.flash` | `tone` (success/warning/error/info), `message` |
| `_toast` | `.toast` (in `.toasts`) | `tone`, `title` (req), `message` |

### Data-bound components

**`_definition_list`** — `.dl` (used for inspect / env)
Local `items`: array of `[key, value]` pairs **or** hashes
`{ key:, value:, secret: }`. When `secret: true` the value renders masked
(`••••••`) with a `secret` tag — never the real value.

**`_container_row`** — `.crow` — expects `container` responding to:
`#status` (running|exited|restarting), `#health` (healthy|unhealthy|starting|none),
`#short_name`, `#version` (sha, shown truncated to 7), `#image`, `#uptime`
(humanized string), `#ports` (Array<String>), `#role`.
Shows the lifecycle status pill **and** a health dot so both are scannable.

**`_service`** — `.service` — expects `app` (a **KamalApp**) responding to:
`#service`, `#destination`, `#roles` (Array<**Role**>). Each Role responds to
`#name` and `#containers` (Array of the `_container_row` contract). Optional
local `summary`: array of `[label, status]` for header chips. Renders the full
**service → role → containers** group (the dashboard centerpiece). It is wrapped
in a container query so the row collapses gracefully when narrow.

**`_log_viewer`** — `.logs` (dark terminal panel) — locals:
`title`, `lines` (array of `{ time:, level:, message: }`, level ∈
info|warn|error|debug), `following` (bool — follow toggle), `dom_id` (Turbo
target stem; body is `#<dom_id>-body` so streams can append lines).

### Shared model → component map

| Model | Methods | Rendered by |
|---|---|---|
| `KamalApp` | `service, destination, roles[]` | `_service` |
| `Role` | `name, containers[]` | `_service` |
| `Container` | `status, health, short_name, version, image, started_at, uptime, ports[], role, service, kind` | `_container_row` |
| `Accessory` | `name, service, container` | dashboard accessories table |
| `Domain` | `host, service, path_prefix, target, tls, state` | domains table |

---

## 5. Layout & shell

`application.html.erb` renders `.app` → sticky `.topbar` → `.app__main`
(centered, `--content-max`). The topbar holds: the **kamal·ui** wordmark, a
destination/env `select-chip`, primary `nav-item`s (Dashboard / Domains /
Activity), a connection-status `dot` (`Live`), and an `avatar` user-menu
placeholder. Pass `content_for(:bare)` to opt out of all chrome (used by login).
Active nav is driven by `@current_nav`.

Page scaffolding helpers: `.page-head` / `.page-head__title` / `__desc`,
`.section` / `.section__head` / `.section__title`, and tiny layout utilities
`.stack`, `.row`, `.row-between`, `.wrap`, `.grow`, plus `.muted/.subtle/.faint/
.mono/.truncate/.tnum`.

---

## 6. Viewing the mockups

Boot the app — root redirects to the dashboard:

```
bin/rails server
```

| Screen     | URL |
|------------|-----|
| Dashboard (hero) | `/` or `/mockups/dashboard` |
| App detail | `/mockups/app` |
| Domains    | `/mockups/domains` |
| Activity   | `/mockups/activity` |
| Login      | `/mockups/login` |

All mockups are **demo-only** (`MockupsController`, sample `Struct` data, no auth,
no Docker). Dark mode follows the OS appearance setting. Replace the sample
objects with live ones that respond to the contracts above to go real.

---

## 7. Principles

- Warm ivory canvas, crisp white cards floating on it; one cool teal accent used
  with restraint (active nav, key actions, chart lines, links, focus rings).
- Semantic status colors stay instantly readable; everything else is warm-neutral.
- 1px warm borders, large soft radii (cards 16px, pill controls), soft *warm*
  shadows; generous whitespace and big, confident headings do the work.
- Status-first, scannable rows; tabular numerals for every metric.
- Small, reusable class set over a sprawling utility framework.
- Markup is Turbo-friendly (stable ids on logs/toasts for Streams).
- Responsive is first-class: a `≤640px` layer + a `.crow` container query keep
  every screen beautiful on phones as well as desktop.
