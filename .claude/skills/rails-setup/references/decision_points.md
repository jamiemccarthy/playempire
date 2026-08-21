# Decision points

rails-setup is opinionated, but several choices genuinely vary by user
and environment. At each of the points below, **pause and call
`AskUserQuestion`** with the options listed. Record the answer in the
scratchpad's Decisions section in the same edit that completes the
step.

## How to use this catalog

- Phase 0 + Phase 1 are decision-dense; Phase 2 has one decision; later
  phases mostly just follow the default workflow.
- Each entry lists: when to ask, why it matters, options (recommended
  first), and what changes downstream.
- Always include the recommended option first, with `(Recommended)`
  appended to the label, per the `AskUserQuestion` convention.
- **Skip the question** if the scratchpad already has an answer
  recorded — don't re-ask on a resumed session.
- Always offer the user the freedom to choose "Other" (the AskUserQuestion
  tool adds this automatically). If they pick Other, ask once more for
  the specifics, record verbatim, and don't try to coerce into one of
  the canonical options.

---

## Phase 0 — preflight decisions

These get answered before any file is touched (apart from the
scratchpad install in CLAUDE.md). Each is durable (folded into CLAUDE.md
proper at end of setup).

### Repo-state detection (automatic, no prompt — but may halt or branch)

Before any decision question, run:

```bash
basename "$PWD"                       # current dir name
git remote get-url origin 2>&1        # what does origin point at?
```

Then act on the result:

- **`basename == "rails-base"`** → this is the foundation repo itself,
  not a fork. **Halt setup.** Tell the user: clone into a fresh
  directory first (e.g., `git clone https://github.com/jamiemccarthy/rails-base
  my-new-project`), then re-invoke this skill from inside that new
  directory. Do not proceed.
- **`basename != "rails-base"` AND `origin` URL contains `rails-base`**
  → the user has cloned but hasn't repointed git. Before continuing,
  the user needs to **reset git history** so their commits don't land
  in the rails-base repo. **Do not run `rm -rf .git` from Claude** —
  it's destructive and irreversible without backup. Instead, tell the
  user verbatim:

  > Open a new terminal window, cd into this directory, and run these
  > commands yourself:
  >
  > ```bash
  > rm -rf .git
  > git init
  > git add .
  > git commit -m "Initial commit from rails-base"
  > # then either:
  > gh repo create <project-name> --private --source=. --remote=origin --push
  > # or, if skipping gh, create the repo via the GitHub web UI and:
  > git remote add origin git@github.com:<user>/<project-name>.git
  > git push -u origin main
  > ```
  >
  > Come back when you're done.

  Wait for confirmation, then re-check `git remote get-url origin` to
  confirm the repointing took.

- **`basename != "rails-base"` AND `origin` is unset OR points at the
  user's own repo** → proceed normally.

### D0.1 — Ready to start setup?

**When**: very first decision question, after repo-state detection
above has either halted or proceeded.

**Skip this question if** the scratchpad already exists with a Status
other than "ready to start" — that means setup is already underway,
just resume at the recorded step.

**Why ask**: the user may have invoked the skill exploratorily, may
want to read up first, or may want to do parts manually.

**Options**:
- "Yes, start now" (Recommended)
- "Not yet — I want to read this skill first"
- "I want to do part of it manually" — follow up: which parts?
  Record in scratchpad notes; skip those steps when reached.

**Downstream**: "yes" → proceed to D0.2 (project name). After D0.2,
**create the scratchpad in CLAUDE.md** from `scratchpad_template.md`
**and in the same edit delete the `## Rails-Base Foundation Repo`
section** (the skill performs both file edits — that block has done
its job once setup begins). Set Status to `Phase 0, step 5 (D0.3) — in
progress`, then proceed to D0.3.

### D0.2 — Project name

**When**: immediately after D0.1 = yes, before the scratchpad install.

**Why it matters**: the project name flows into ~10 different files
(`config/application.rb` module name, `config/database.yml` DB names
in dev/test/prod, `config/cable.yml` channel prefix,
`app/views/pwa/manifest.json.erb`, `config/deploy.yml`, the GitHub
repo, the ghcr.io image name, etc.). Lock it in before any rename
happens, and never rename twice.

**Format**: free-text AskUserQuestion. Mention that if the user
doesn't know the project's real name yet, a code name is okay. They
may supply the name in any casing they prefer (PascalCase, snake_case,
or kebab-case) and the skill derives all three forms from whichever
they gave:

- **`CamelCase`** (e.g. `CookingTracker`) — used for the Ruby module
  name in `config/application.rb` and class names that the project
  generators produce.
- **`snake_case`** (e.g. `cooking_tracker`) — used for database
  names, file paths, Kamal `service:`, env-var prefixes, etc.
- **`kebab-case`** (e.g. `cooking-tracker`) — used for the GitHub
  repo name, ghcr.io image name, the project directory name if
  the user didn't already create one.

Whichever casing the user provides, normalize to all three forms and
confirm with them before proceeding. Reject pathological inputs
(starts with a digit; contains spaces, slashes, dots, or non-ASCII)
and re-ask.

Also derive a **Title Case** form (e.g. `CookingTracker` → `Cooking
Tracker`) for human-facing display strings — the `<title>` fallback
in `app/views/layouts/application.html.erb` and the
`<meta name="application-name">` content. Default is the CamelCase
form split on case boundaries; offer the user a chance to override
with a friendlier name ("Cooking Tracker" vs. "CT for Kids", etc.).
Record it alongside the three programmatic forms.

**Recording**: write all four forms into the scratchpad's "Detected
environment" block as separate lines (Project name (CamelCase /
snake_case / kebab-case / Title Case)). This is the canonical
reference; do not re-derive from `pwd` or git remote during later
phases.

### D0.3 — Project description (free-form, with fit-check)

**When**: after D0.2 + scratchpad install, before D0.4.

**Why it matters**: rails-base is an opinionated foundation for a
specific shape of project — a Rails 8 server-rendered web app, Postgres
+ Hotwire, Kamal/Hetzner deploys, possibly with some AI features
proxied through Cloudflare. Forks for projects that don't match that
shape will hit friction quickly. This question gives Claude one
explicit chance to check fit before any infrastructure work begins,
and gives the user a single place where the project's purpose is
recorded for every future Claude session to read.

**Format**: free-text AskUserQuestion. Prompt the user verbatim:

> Describe what this project is in 1–3 sentences. Plain prose, no
> structure. Something like:
>
> > "A meal-planning tool for families — weekly menu drafts,
> > shopping-list export, calendar invites."
> >
> > "An internal admin dashboard for our customer-support team to
> > triage Zendesk tickets and update Stripe subscriptions."
>
> This gets folded into CLAUDE.md as the `## Project` section so future
> Claude sessions know what they're working on.

**Then assess fit.** Read the user's answer carefully and judge it
against rails-base's shape:

- **Fits well** (the default for most web apps): full-stack Rails,
  user-facing or internal, persistent data, server-rendered with some
  Hotwire interactivity, possibly AI-backed. **→ Record the description
  in the scratchpad under "Project description" and continue to D0.4.**
- **Doesn't fit** — pause and explain why, suggest alternatives, **then
  ask the user how they want to proceed.** Don't unilaterally halt;
  the user may have reasons for picking rails-base anyway. Common
  mismatch cases:
  - **Pure static site / blog with no interactivity** (e.g. "marketing
    site for my consulting practice") → suggest Astro, Hugo, Eleventy,
    or even GitHub Pages. Rails ships a lot of infrastructure
    (Postgres, Solid Queue, Kamal/Hetzner) that's pure overhead for a
    static site.
  - **Real-time / WebRTC / heavy WebSocket app** (chat, collaborative
    editing, live video) → Rails can do it, but Phoenix LiveView,
    Elixir/OTP, or Node/Socket.io give better per-connection economics.
  - **CLI tool / library / gem** → wrong project type entirely.
    Suggest `bundle gem`. Halt unless the user has a good reason.
  - **Mobile app backend with no web UI** → likely API-only (D0.5
    handles), but if the user describes a pure mobile backend with no
    admin UI, mention that Rails-API + a separate Hono/Nest.js/Fastify
    stack are also viable.
  - **Heavy data-science / ML training workload** (the *training*
    side, not the *inference* side — inference via Anthropic etc. is
    fine) → Python + Jupyter + a workflow tool (Prefect, Airflow,
    Dagster) is usually the right shape. Halt unless the user wants
    Rails as a UI wrapper.
- **Fits with caveats** — record the description AND note adjustments
  needed in the scratchpad's "Notes" section. Examples:
  - "Pure GraphQL API for a mobile app" → "Use D0.5 = API-only AND add
    `graphql` gem; skip rails-authentication (token auth instead)."
  - "B2B SaaS with multi-tenancy" → "Default rails-authentication is
    single-tenant; plan to extend with an account/membership model."
  - "Internal tool with SSO only" → "Skip rails-authentication;
    integrate omniauth or SAML at Phase 3."

**Recording**: write the description verbatim into the scratchpad as
`Project description: <prose>`. If fit caveats came up, also add a
"Fit caveats" bullet under Notes summarizing the adjustments. The
description will be folded into CLAUDE.md proper at end of setup as
a top-level `## Project` section.

### D0.4 — Homepage controller

**When**: after D0.3, before D0.5.

> Note: D0.3's fit-check may have already established that the
> project wants something non-default for the homepage (e.g. a
> public-facing landing page vs. a logged-in dashboard). Factor that
> into the question if relevant.

**Why it matters**: the launch gate (Phase 3) renders a placeholder
view and needs a controller + root route. Most projects want a
dedicated `HomepageController` so the homepage isn't entangled with
other resources. Some projects prefer to fold the homepage into an
existing/upcoming controller (`PagesController`, `WelcomeController`,
a top-level resource controller, etc.).

**Options**:
- "Yes — generate a dedicated `HomepageController`" (Recommended)
- "Use a different controller name" — follow up: what should it be
  called? Validate it's a single PascalCase token (no `Controller`
  suffix in the answer; the skill adds it).

**Downstream**: in Phase 3 step 9, run `bin/rails generate controller
<ChosenName> coming_soon`, add `root "<chosen_name_underscored>#coming_soon"`
to `config/routes.rb`, and write the `coming_soon.html.erb` placeholder
into the generated view directory.

### D0.5 — API-only or full-stack?

**Why it matters**: API-only projects skip Hotwire, SCSS, asset
pipeline, cookie sessions, CSRF, and the launch-gate view. Roughly
half of Phase 1 (dartsass, foreman, SCSS housekeeping) and several
Phase 3 steps (asset_host, launch-gate template) become irrelevant.

**Options**:
- "No — full-stack Rails with server-rendered views and Hotwire"
  (Recommended)
- "Yes — API-only"

**Downstream — if API-only**:
- Replace rails-base's view scaffolding via `rails new . --api
  --force` over the existing tree. **Warn the user before running:**
  this will interactively ask "keep or replace?" for every file
  Rails wants to overwrite (likely 10–20 prompts). Have them decide
  per-file as Rails asks; rails-base's hardened versions should
  usually be kept.
- Skip Phase 1 steps for dartsass / foreman / SCSS / SCSS housekeeping.
- Skip Phase 3 steps for asset_host, Active Storage R2, view-bearing
  launch gate. Replace the launch-gate placeholder with a JSON
  `503 Service Unavailable` response.
- At Phase 6 handoff, **don't** recommend the `rails-authentication`
  skill — it builds a cookie-based 3-stage signup flow that doesn't
  apply. The user will likely want token-based auth; note that
  rails-base doesn't have a skill for that.
- Mention `jsonapi-serializer` or `blueprinter` for serialization,
  and `graphql` for GraphQL endpoints, as gem suggestions if they
  haven't picked one.

### D0.6 — Devcontainers?

**Why it matters**: enabling devcontainers means running `rails new .
--devcontainer --force` over the existing rails-base tree. **This
will prompt for conflicts on every file Rails wants to overwrite**
with very little context per prompt. Unavoidable; flag it up front.

**Options**:
- "No — develop on the host directly" (Recommended)
- "Yes — use devcontainers (VS Code Dev Containers extension)"

**Downstream — if devcontainers**:
- Warn the user about the `rails new --devcontainer --force` prompt
  storm before running it. Same guidance as D0.5 — keep rails-base's
  hardened versions when in doubt.
- After `rails new`, add the user's editor to `.devcontainer/Dockerfile`
  (default `vim`) and set `EDITOR` in `.devcontainer/devcontainer.json`
  `containerEnv`:
  ```dockerfile
  RUN apt-get update && apt-get install -y vim git && rm -rf /var/lib/apt/lists/*
  ```
  ```json
  { "containerEnv": { "EDITOR": "vim" } }
  ```
- Tell the user: install the VS Code "Dev Containers" extension, then
  Command Palette → "Dev Containers: Reopen in Container".
- D1.4 (Docker presence) and D1.5 (Postgres setup) are still relevant
  — the devcontainer's `compose.yaml` will provision its own Postgres,
  which can replace the standalone Docker postgres-dev step. Note
  the swap in scratchpad.

---

## Phase 1 — local bootstrap decisions

### D1.1 — OS / arch detection (automatic, no prompt)

**When**: very early in Phase 1, before any tool install.

**How**:

```bash
uname -sm
```

Record both fields in the scratchpad's "Detected environment" section.
Common values:

| `uname -sm` | OS family | Arch |
|---|---|---|
| `Darwin arm64` | macOS on Apple Silicon | arm64 |
| `Darwin x86_64` | macOS on Intel | amd64 |
| `Linux x86_64` | Linux | amd64 |
| `Linux aarch64` | Linux on ARM | arm64 |

Don't ask the user — `uname` is authoritative. This affects later
guidance: Homebrew is only on macOS, the prod-arch local test command
(see the `rails-stack` skill's `references/local-dev-troubleshooting.md`)
only matters when arch ≠ amd64.

### D1.2 — Ruby version manager

**When**: Phase 1, before `bundle install`. **Skip if** `ruby -v` shows
a satisfactory version of Ruby (≥ 4.0.5 — match `.ruby-version`) and
`which ruby` doesn't point at the system Ruby — assume the user already
has their preferred manager set up.

**Why it matters**: rails-base needs Ruby 4.0.5. The manager choice has
long-term implications: how to upgrade Ruby, whether `.ruby-version`
auto-switches, what `bundle install` sees.

**Options** (when Ruby isn't already installed satisfactorily):
- "rbenv via Homebrew" (Recommended) — minimal, widely used, honors
  `.ruby-version` automatically. Install command:
  ```bash
  brew install rbenv ruby-build
  rbenv install 4.0.5
  rbenv global 4.0.5
  ```
- "rv" — newer, faster (Rust-based); fine if user prefers it.
- "chruby" — minimal shell-based switcher; fine.
- "mise" or "asdf" — multi-language managers; fine if user already
  manages other languages with them.
- "rvm" — accept but don't recommend (intrusive shell modifications;
  larger surface area). If user picks it, just install and continue.
- "Something else" — accept, ask user to install Ruby 4.0.5 their
  preferred way, then continue when `ruby -v` confirms.

**Downstream**: record in scratchpad. Future debugging sessions need to
know to run e.g. `rbenv rehash` vs `mise install`.

### D1.3 — GitHub CLI install

**When**: Phase 1, before any GitHub interaction.

**Why it matters**: `gh` makes Phase 5 (adding GitHub Actions secrets) and
later operations (CI status, PR creation) much smoother. Without it,
those become browser clicks.

**Options**:
- "Install and authenticate gh CLI" (Recommended) —
  ```bash
  brew install gh
  gh auth login   # interactive; walk user through the prompts
  ```
- "Skip — I'll do GitHub things in the browser" — accept; flag that
  Phase 5 will need manual UI clicks.

### D1.4 — Docker provider

**When**: Phase 1, before the Postgres step.

**Why it matters**: rails-base assumes Docker for local Postgres and
prod image builds (Kamal). Without Docker the skill can't proceed in
its standard shape.

**Options**:
- "Docker Desktop" (Recommended on macOS) —
  `brew install --cask docker`; user accepts licensing terms.
- "Rancher Desktop" — `brew install --cask rancher`; license-friendly
  alternative, also works.
- "Colima" — lighter-weight Docker on macOS; also works.
- "Already installed" — confirm `docker ps` works before proceeding.
- "I don't want Docker" — branch is invasive: prod image builds and
  Kamal both depend on it. Flag the downstream cost; only proceed if
  user confirms they understand.

### D1.5 — Postgres setup

**When**: Phase 1, after Docker is in place (or D1.4 = "no Docker").

**Why it matters**: rails-base uses pgvector + Postgres-backed Solid
Cache/Queue. Switching away from Postgres contradicts most of the
skill's assumptions.

**Options**:
- "Docker pgvector/pgvector image" (Recommended) — runs the standard
  `docker run` from Phase 1; pgvector available out of the box.
- "Native Postgres via Homebrew" — `brew install postgresql@<ver>` +
  `brew services start postgresql@<ver>`; pgvector requires
  `CREATE EXTENSION vector` (the Homebrew package may not bundle it
  — confirm before proceeding).
- "SQLite" — flag heavily that the rest of the skill assumes Postgres
  (Solid Queue/Cache `connects_to`, pgvector, Neon in prod). Don't
  proceed without explicit confirmation.
- "I have Postgres running elsewhere" — confirm the connection string
  works; skip the Docker step.

### Sub-step: host-port collision check

If D1.5 = Docker pgvector or native install, the skill runs a
collision check before issuing the `docker run` command. Already
documented in SKILL.md Phase 1 step 5; in short:

```bash
docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Ports}}' | grep -iE 'postgres|pgvector' || true
lsof -i :5432 -sTCP:LISTEN 2>/dev/null || true
```

Parse the bound host ports from each running container's
`0.0.0.0:HOST->5432/tcp` and from `lsof`'s output. Pick the lowest
free port starting at 5432 and `AskUserQuestion` to confirm.

Mention that `docker ps` only lists **running** containers — other
forks of rails-base on disk with stopped Postgres containers will
reclaim their configured host port when started, so picking a new
free port is the safe default even when nothing collides today.

Record the chosen port in the scratchpad's Detected environment
block as `Postgres host port: <N>`. Phase 1 step 9 reads it to
configure `database.yml` — and ONLY in the `development:` /
`test:` blocks, never `default:` (see SKILL.md high-impact
gotcha #24).

### D1.6 — Postgres major version

**When**: only relevant if D1.5 = Docker pgvector or native install.
Skip otherwise.

**Why it matters**: production Neon will run a specific Postgres major.
Dev/test should match so `strong_migrations.target_version` and SQL
behavior are consistent.

**Options**:
- "18" (Recommended) — what `config/initializers/strong_migrations.rb`
  targets out of the box; matches Neon's current supported major.
- "17" / "16" / "15" — also supported by the pgvector image, but
  lower `strong_migrations.target_version` to match.

### D1.7 — Image variant processor

**When**: Phase 1, before `bundle install`. **Skip the question** if
the project will never serve image variants (rare — most apps end up
needing them eventually).

**Why it matters**: Rails 8.1's default is
`config.active_storage.variant_processor = :vips`, but that default
only kicks in if `ruby-vips` is loadable at runtime. The
`image_processing` gem's 2.x release demoted both `ruby-vips` and
`mini_magick` from hard transitive deps to soft deps, so a future
dependabot bump can silently leave the project without a working
variant processor (symptom: `LoadError: cannot load such file --
vips` the first time a `representation` / `variant` is requested in
dev; prod tends to be fine because the Dockerfile installs libvips
in the base stage).

rails-base pins `gem "ruby-vips"` explicitly in the Gemfile so the
hard dep survives an `image_processing` bump. Picking mini_magick
instead means replacing that pin.

**Options**:
- "vips (ruby-vips + libvips)" (Recommended) — Rails 8.1 default,
  faster, lower memory than mini_magick, and the active upstream.
  rails-base ships this pre-pinned.
- "mini_magick (ImageMagick CLI shellout)" — supported but slower;
  replace `gem "ruby-vips"` with `gem "mini_magick"` in the Gemfile
  and set `config.active_storage.variant_processor = :mini_magick`
  in `application.rb`.

**Downstream — if vips (default)**:
- Install libvips at the OS level **before `bundle install`**:
  - macOS: `brew install vips`
  - Linux: `sudo apt-get install libvips`
- Dockerfile already installs `libvips` in the base stage — no
  edit needed for production.
- `.github/workflows/ci.yml` installs `libvips` in both
  `Install packages` steps — no edit needed for CI.

**Downstream — if mini_magick**:
- Install ImageMagick at the OS level:
  - macOS: `brew install imagemagick`
  - Linux: `sudo apt-get install imagemagick`
- Add `config.active_storage.variant_processor = :mini_magick` in
  `config/application.rb`.
- Replace `gem "ruby-vips"` with `gem "mini_magick"` in the Gemfile.
- Update the Dockerfile to install `imagemagick` instead of `libvips`
  in the base stage; same for `ci.yml`'s `Install packages` steps.

---

## Phase 2 — service signup decisions

### D2.0 — Region pairing (VM, database, and object storage)

**When**: at the start of Phase 2, before the Hetzner VM is created. It
has to come first because it also decides the Neon region and the R2
bucket location, and two of those three are painful to change later.

**Why it matters**: the app server and its database must be in the same
region. A single page render fires many queries, so cross-region latency
is multiplied by the query count on every request. Webpage load latency,
by contrast, is one round trip per interaction and far more forgiving of a
few tens of milliseconds. So the pairing is chosen for the app-to-database
hop, not for where the users are — unless the users are both concentrated
and latency-sensitive.

**Check current prices and locations before asking.** What follows is a
snapshot from **2026-08-16**, and the numbers are the part most likely to
have moved. Spend a minute confirming:

- **Hetzner** — the server-creation screen in the Cloud console is
  authoritative for which server lines exist in which location, and at
  what price. `https://www.hetzner.com/cloud/` carries the price list.
  Hetzner's docs also publish a page on per-location product availability.
- **Neon** — `https://neon.com/docs/introduction/regions` lists the
  regions available, which constrains what the VM can usefully pair with.
- **Third-party price aggregators are stale and should not be trusted
  over the console.** As of the snapshot, several were quoting a Hetzner
  US price roughly a quarter of the real one.

**What was true at the snapshot**, and the reasoning behind it, which
should outlast the numbers:

Hetzner's reputation for cheapness is (was?) a European phenomenon. The
cost-optimized **CX** (Intel) and **CAX** (Ampere ARM) lines existed only
in Falkenstein, Nuremberg, and Helsinki. The US and Singapore locations
offered the pricier CPX and CCX lines only.

| | Europe | United States |
|---|---|---|
| Hetzner | Nuremberg or Falkenstein, CX line, ~$6.49/mo, 2 vCPU / 4 GB / 20 TB traffic | Ashburn, CPX11, ~$20.49/mo, 2 vCPU / 2 GB / 1 TB traffic |
| Neon | `aws-eu-central-1` (Frankfurt) | `aws-us-east-1` (N. Virginia) |
| R2 bucket | Western Europe (WEUR) | Eastern North America (ENAM) |
| App↔DB | ~5–8 ms | ~1–3 ms |

So the European pairing was three times cheaper, with twice the RAM and
twenty times the traffic allowance. Note this was not an argument for a
cheaper provider — DigitalOcean, Linode, and Vultr all charged roughly
$24/mo for a comparable 2 vCPU / 4 GB box. Hetzner's US pricing was
normal for the US market.

The RAM difference mattered on its own. This stack runs Puma, the Solid
Queue worker (`bin/jobs` via `Procfile`/Kamal), and kamal-proxy on one
box, and a rolling deploy briefly runs two app containers at once. 2 GB
is usually-doable but tight for that; 4 GB is fine.

**Format**: a single-select question, asked once the current prices are
in hand.

**Options**:
- "Europe — Hetzner Nuremberg + Neon Frankfurt + R2 WEUR (Recommended)"
- "United States — Hetzner Ashburn + Neon us-east-1 + R2 ENAM"

Recommend Europe unless the project knows its users are US-concentrated
and latency-sensitive. If the snapshot above no longer holds — if Hetzner
has brought its cheap lines to the US, or the price gap has closed — say
so plainly and re-derive the recommendation from what you found.

**Three traps, none of which depend on current pricing:**

- **Don't pair Helsinki with Neon Frankfurt.** About 1,500 km, ~25–30 ms
  app-to-database, paid on every query of every request. Helsinki only
  makes sense if Neon adds a Nordic region.
- **Prefer x86 (CX/CPX) over ARM (CAX)** even when ARM is comparably
  priced or cheaper. GitHub Actions runners are x86_64, and both the
  Dockerfile and `ci.yml` assume amd64, so an ARM host means either QEMU
  emulation in the build or moving CI to ARM runners. Neither is hard,
  but neither is free, and this skill does not walk through either.
- **The R2 bucket follows the VM, not the developer.** R2's default
  placement is "nearest the caller", which is wrong whenever the
  developer and the VM are on different continents. See
  `services_signup.md` § Cloudflare R2 — a bucket name's region is fixed
  the first time that name is used, permanently, so this is the one of
  the three that cannot be corrected in place.

Record the answer in the scratchpad; Phase 2's Hetzner, Neon, and R2
steps all read it.

### D2.1 — Service opt-outs

**When**: at the start of Phase 2, before any external account work.

**Why it matters**: the default stack is 8 services
(Hetzner, Neon, Cloudflare, Sentry, BetterStack, Resend, R2, Docker
Hub). For a private hobby project, the user may want to skip some.

**Format**: a multi-select question (set `multiSelect: true`).

**Options** (the user can pick any to skip):
- "Use all 8 default services" (Recommended)
- "Skip Sentry (no error monitoring)"
- "Skip BetterStack (local logs only, no aggregation)"
- "Skip transactional email entirely (mailers no-op)"
- "Skip R2 (no Active Storage for big assets)"

Each skip has a Phase 3 cost:
- **Skip Sentry**: remove `Sentry.init` from
  `config/initializers/sentry.rb` (or delete the initializer); remove
  `SENTRY_DSN` from required env vars.
- **Skip BetterStack**: omit the Vector install on the VM (Phase 4
  step 4) and the post-deploy log filter.
- **Skip transactional email**: production mailer defaults to no-op;
  document clearly that mailers won't actually deliver. Also skip
  D2.2 entirely (no provider to pick), and remove `gem "resend"` +
  `config/initializers/resend.rb` from the project.
- **Skip R2**: omit the `cloudflare:` Active Storage stanza,
  `active_storage.service = :local`, no `asset_host`.

Record every opt-out in the scratchpad. Phase 3 reads this section
to decide what to include.

### D2.2 — Email provider

**When**: immediately after D2.1, only if D2.1 did **not** include
"Skip transactional email." Skip otherwise.

**Why it matters**: Resend's free tier is one-domain-only. The
moment the user wants to send from a second domain (a sister
project, a different brand), Resend forces a $20/mo paid plan.
Brevo's free tier is 300 emails/day across unlimited domains —
better economics for solo devs who launch multiple side projects,
worse free-tier ceiling per single project (300/day vs Resend's
~100/day on free).

**Options**:
- "Resend" (Recommended for a single primary project) — slickest
  DX, modern dashboard, generous free tier per domain, but
  one-domain-only on free.
- "Brevo" (Recommended if you'll run multiple projects on a single
  free tier) — SMTP-based, multi-domain on free tier. Setup is
  fiddlier (see `services_signup.md` § Brevo gotchas).

**Downstream — if Resend**: keep the rails-base default
(`gem "resend"`, `config/initializers/resend.rb`,
`delivery_method: :resend` in `production.rb`). The secret name is
`RESEND_API_KEY` (in `.kamal/secrets`, GitHub Actions secrets, and
`deploy.yml` `env: secret`).

**Downstream — if Brevo**:
- Remove `gem "resend"` from `Gemfile`; delete
  `config/initializers/resend.rb`. Action Mailer talks SMTP natively
  — no replacement gem needed.
- Change `production.rb`'s mailer block to `delivery_method = :smtp`
  with `smtp_settings` pointed at `smtp-relay.brevo.com:587`. See
  `production_rb_snippets.rb` for the exact block.
- The secret name is `BREVO_SMTP_KEY` everywhere `RESEND_API_KEY`
  appears (`.kamal/secrets`, GHA secrets, `deploy.yml`
  `env: secret`).
- The SMTP **login** is an auto-assigned synthetic email of the
  form `<numeric-id>@smtp-brevo.com` (NOT the user's signup email).
  Record it in the scratchpad as `BREVO_SMTP_LOGIN` so future
  `production.rb` edits don't lose it; either bake the literal value
  into `production.rb` or read from `ENV["BREVO_SMTP_LOGIN"]`
  (a public value — not really secret).
- DNS records (SPF / DKIM / DMARC) can be added at the current
  registrar **immediately** to start propagation, then duplicated
  at Cloudflare in Phase 4 before nameserver cutover. See
  `services_signup.md` § Brevo.

**Record**: D2.2's answer in the scratchpad's Decisions log. Durable
— folds into the `## Project environment` section at end of setup.

---

## Phase 6 — design aesthetic decision

### D6.1 — Frontend design aesthetic

**When**: late in Phase 6, after production is verified and durable
decisions are folded into CLAUDE.md proper, before the handoff step.

**Skip this question entirely if** D0.5 = API-only — there are no
views to style.

**Why it matters**: rails-base ships a bare `application.scss` stub.
The user is about to start building real frontend features. Without a
deliberate aesthetic locked in early, the first few views accrete
inconsistent fonts/colors/spacing, and the cost of unifying them
later is multiples of doing it once now. The aesthetic doesn't have
to be final — it can evolve — but it has to be *a thing* that future
Claude sessions can read and respect.

**The artifact this produces**: `docs/STYLEGUIDE.md` (semantic role of
each color token, surface system, typography roles, button variants
with surface dependencies, link styles, form elements, "what not to
do"), plus a populated `_tokens.scss` and a skeleton `_app.scss` with
the button comment block. CLAUDE.md gains a one-line reference: "when
touching SCSS, load `docs/STYLEGUIDE.md` first."

**How to do the actual design work**: invoke the
`frontend-design:frontend-design` skill, which is purpose-built to
produce distinctive, production-grade design systems that don't read
as generic AI default. **Don't write a styleguide longhand from this
skill** — hand off to that skill with the aesthetic preset chosen
below as input, and let it generate the tokens, scales, and
documentation.

**Options** — pick a starting aesthetic. Each is a coherent direction,
not a literal palette; the frontend-design skill takes the choice and
produces actual tokens/typography/buttons:

- "Clean utilitarian / modern SaaS" (Recommended for projects without a strong thematic identity) —
  neutral grays, single accent color (often blue or green), system
  font stack or Inter, generous whitespace, minimal ornament. Reads
  like Linear, Notion, Vercel's dashboards. Safe default; easy to
  evolve toward something more distinctive later if the project
  grows a personality.
- "Editorial / newspaper" — serif body (Source Serif, Lora, IBM Plex
  Serif), monochrome palette with one accent, content-first hierarchy,
  generous line-height. Reads like Substack, The New York Times, a
  long-form blog. Good for projects where reading is the primary
  activity.
- "Warm / handcrafted" — cream or parchment background, serif
  headings with character (Cinzel, Cormorant), warm accent color,
  textured surfaces, card-based layouts. Reads like a journaling
  app, a recipe site, or a fantasy sourcebook. Good when the project
  has a distinct thematic identity.
- "Dark futurist / dev tool" — near-black background, sharp sans
  (Inter, Geist, IBM Plex Sans), neon or saturated accent, high
  contrast, monospaced UI labels. Reads like Linear dark mode,
  Vercel, or developer-focused SaaS. Good for technical/professional
  audiences.

If the user picks "Other," ask them to describe the aesthetic in
their own words (mood / references / 1-2 example sites they admire),
then pass that description as the prompt to the frontend-design
skill.

**Downstream**: this is durable. The aesthetic the user picks shapes
every UI decision from this point on. Record in scratchpad's
Decisions log and fold into CLAUDE.md proper at end of setup
(alongside the other durable answers from earlier phases).

---

## Phase 3 onward

By Phase 3, the foundational decisions are locked. Phase 3 itself
reads the scratchpad and applies whatever branches were chosen; it
generally doesn't need to pause for more questions. If something
ambiguous comes up mid-phase (e.g. the user's domain has an unusual
TLD, or their Hetzner location isn't the default), ask one-off and
record under "Notes" in the scratchpad — don't add to this catalog
unless the question recurs across projects.
