---
name: rails-setup
description: Take a freshly forked Rails 8 project from rails-base to a bare-bones single-page production site. Sets up the full opinionated stack — Hetzner VM, Cloudflare DNS+SSL, Neon Postgres, R2 storage, Sentry, BetterStack, Resend, GitHub Actions CI/CD, rack-attack, semantic logging, launch-gate Flipper flag — via a decision-driven workflow that pauses at foundational choices (API-only vs full-stack, devcontainers, Ruby version manager, Docker provider, Postgres setup, service opt-outs) and records answers in a CLAUDE.md scratchpad for resumability. Use this whenever the user is starting a new Rails project, mentions setting up a new app, references rails-base, or asks about deploying a new Rails project to Hetzner / Cloudflare. Trigger even when "setup" isn't said explicitly — "I'm starting a new project", "let's get this app deployed", "wire up production for newproj", "configure Sentry/Cloudflare/Kamal for this project" all match. Also load whenever a forked-but-not-yet-set-up rails-base repo is detected and the user hasn't started yet — the skill's first action is to ask if they're ready. Skip only if the project already has production wired up, or doesn't use this stack (Heroku, AWS RDS, Tailwind, Devise).
---

# rails-setup

Walks the user + Claude through everything between forking
`https://github.com/jamiemccarthy/rails-base` and pushing the first deploy
to a real domain over HTTPS. End state: `git push origin main` triggers
GHA → Kamal → live site at `https://yourdomain.com/`, gated behind a
Flipper launch flag, with logs flowing to BetterStack and errors to
Sentry.

This is a long workflow — six phases. It assumes the user has accounts
at GitHub, Hetzner, Neon, Cloudflare, Sentry, BetterStack, and Resend,
and already owns the target domain.

The skill ships verbatim configuration files in `references/`. Prefer
copying those over re-deriving config from memory — the files encode
specific gotchas (frozen exception handling, `region: auto` hardcoding,
DATABASE_URL dummy-value at precompile time) that aren't obvious.

## Decision-driven, not runbook-driven

This skill does **not** barrel through every phase. At well-defined
points it pauses and asks the user via the `AskUserQuestion` tool. The
full catalog of questions, recommended options, and downstream branches
lives in `references/decision_points.md` — load it at the start of
Phase 0 and consult it again before each numbered decision.

The pattern at each decision point: read the decision entry, call
`AskUserQuestion` with the listed options (recommended option first
with `(Recommended)` appended), record the answer in the scratchpad
in the **same edit** that completes the step, then proceed. Skip a
question if the scratchpad already has an answer recorded — sessions
are resumable and you shouldn't re-ask.

Some decisions are **durable** (Ruby manager, Docker provider, Postgres
setup): record in the scratchpad now, and at the end of setup fold
them into a permanent section of CLAUDE.md proper so future Claude
sessions know what this project actually runs on.

## Before starting — preflight

### MCPs

The skill uses the Sentry and Cloudflare-docs MCPs for verification in
Phase 6 (Sentry test events) and for looking up CF API specifics when
debugging. Check whether they're configured in the project:

```bash
claude mcp list 2>&1 | grep -E "sentry|cloudflare-docs"
```

If either is missing, rails-base ships `.mcp.json.example` at the
repo root with the canonical format. Tell the user:

> Copy `.mcp.json.example` to `.mcp.json`, replace `<your-org-slug>`
> and `<your-project-slug>` with the Sentry slugs you'll create in
> Phase 2, and `claude mcp` will pick it up on the next session
> restart. The file is gitignored.

Don't try to add MCP servers from inside the skill — they're managed
at the harness level, not the project level, and adding them requires
a session restart anyway. Setup can continue without them; the Phase 6
Sentry verification step has fallback instructions.

### Resumability — read the scratchpad first

This is a multi-day workflow. State lives in the project's CLAUDE.md
under a heading literally named `## /rails-setup scratchpad — DELETE
AFTER LAUNCH`. On every invocation:

1. Read CLAUDE.md, look for that heading.
2. **If present**: the Status line tells you exactly where to resume.
   Tell the user "scratchpad shows you're at <Status>, resume there?"
   and confirm. Then run the drift audit per
   `references/drift_audit.md` **before** doing any new work — drift
   accumulated between sessions silently and is cheap to catch now.
3. **If absent**: this is a fresh start. Go to Phase 0.

The scratchpad gets created in Phase 0 step 1 from the template at
`references/scratchpad_template.md`. From that point on, every
session reads it first and updates it as work progresses.

### Launch flag name

Auto-derive from the current month: `:f<YYYYMM>_launched`. Don't ask
the user to pick. The `f` prefix namespaces date-keyed flags so they
don't collide with feature flags later.

## Behavior reminders

- **Never `git push`.** The user deploys, not Claude. End-of-phase
  = "ready for you to commit and deploy."
- **Don't commit unless asked.** Stage and ask first.
- **Inclusive terms.** allowlist/denylist, not whitelist/blacklist.
- **Never print a secrets file.** Not `.env`, `.kamal/secrets`,
  `config/master.key`, or `config/credentials/*.key` — not with `cat`,
  `grep`, `head`, `sed`, or anything else. A value printed to a
  terminal is in the transcript permanently and the only remedy is
  rotating it. Use `bin/secrets names` / `bin/secrets check NAME`
  instead; see CLAUDE.md § Secrets. The `PreToolUse` hook shipped in
  `.claude/hooks/` blocks these commands, but the hook is the backstop,
  not the plan.
- **Boring stack philosophy.** Before adding a gem not already in
  rails-base, ask: is this in Rails core? Can I write 50 lines instead?
- **Sustainability.** No manual ephemeral changes. Anything done on the
  VM goes in `post-deploy`, the Dockerfile, or CLAUDE.md. If a setting
  isn't reapplied on every deploy or recorded in the repo, it'll be
  forgotten and the next reinstall will be broken.
- **Agent teams.** Don't parallelize anything that needs the user's
  browser attention — humans don't multitask well. Phase 2's browser
  walkthroughs are sequential. The file-side work that comes after the
  browser walkthroughs (writing credentials, creating config stanzas)
  can be parallelized if there's enough of it; spawn a team via
  `TeamCreate` then. See CLAUDE.md's "Agent teams" section. Always
  pass `model: "sonnet"` when spawning.
- **Run `bin/rubocop -a` after any code-generating step** (project
  rename, `rails generate controller`, hand-written migrations, etc.)
  before declaring a phase done. First GHA push reliably surfaces
  accumulated lint offenses that local dev never tripped on; cheap to
  autofix at end-of-step, expensive to debug as a failed CI run.
- **When a step needs the user to commit first, gate the next step
  on an explicit `AskUserQuestion`.** Kamal 2 builds from a temp git
  clone (not the working tree — see Phase 4 gotcha below), CI
  re-triggers only on push, and several other steps assume the
  user's working tree is clean and pushed. Don't barrel ahead on
  ambient "go ahead" signals. Ask: "Have you committed and pushed
  your <Phase N> changes?" with Yes / No options. Saves a class of
  silent-failure debugging where Claude's next action runs against
  stale state and the user can't tell why.
- **Run the drift audit at end of every phase and on every resume.**
  See `references/drift_audit.md`. Catches the maximalist-default
  leakage where the user opted out at D2.1 / D2.2 / etc. but rails-
  base's default tokens (`gem "resend"`, `pgvector` in CI,
  `ANTHROPIC_API_KEY` in deploy passthrough, etc.) survived into
  real project code. Fast, mechanical; the cheapest way to catch
  drift before it ships.

## High-impact gotchas — load these before Phase 1

The settings that bite repeatedly live in the **`rails-stack`** skill,
`references/configuration.md`: the storage.yml region and path style, the
assets `.gitignore` glob, the two dummy values `assets:precompile` needs,
`SOLID_QUEUE_IN_PUMA`, where `connects_to :primary` goes, `assume_ssl`, the
`/up` exclusions, `config.hosts`, Cloudflare's SSL mode, the Hetzner firewall
rule, `.kamal/secrets`, the GHA `environment: production` key, and the frozen-
exception trap in the logger initializer.

Load that file at the start of Phase 1 and keep it to hand — re-read it before
each phase. It lives there rather than here because every item stays true after
this skill is deleted.

Three more that belong to other skills: Pagy's `Pagy::Method` API and the
Flipper flag prefix are in `rails-stack`'s `references/gems.md`; `request.head?`
and Brakeman's HTTP Verb Confusion warning are in `rails-testing`.

## Phase 0 — Preflight (foundational decisions)

Goal: detect repo state, capture the user's foundational decisions,
install the scratchpad in CLAUDE.md, and replace the Foundation Repo
block. No code edits yet.

1. **Detect repo state.** Per `references/decision_points.md`
   §"Repo-state detection": check `basename "$PWD"` and `git remote
   get-url origin`. Halt if `basename == "rails-base"`. If origin
   still points at `rails-base`, tell the user to repoint manually
   (in a fresh terminal — **never run `rm -rf .git` from Claude**)
   and wait for them. Otherwise proceed.

2. **D0.1 — Ready to start?** AskUserQuestion. If yes, continue.
   If no, stand by.

3. **D0.2 — Project name.** Required. Free-text; user can supply in
   any casing. Normalize to all three forms (CamelCase, snake_case,
   kebab-case) and confirm with the user. Code name is okay.

4. **Install scratchpad; delete Foundation Repo block.** In ONE
   `Edit` call to `CLAUDE.md`:
   - Replace the entire `## Rails-Base Foundation Repo` section (and
     its body, through the next `## ` heading) with the scratchpad
     template from `references/scratchpad_template.md`.
   - Fill in the project name (all three forms) under Detected
     environment.
   - Set Status to `Phase 0, step 5 (D0.3) — in progress`.

5. **D0.3 — Project description + fit-check.** Free-text prompt for
   1–3 sentences describing what the project is. **Then assess
   fit** per the catalog in `decision_points.md` § D0.3: if it
   doesn't fit rails-base's shape (pure static site, real-time chat,
   CLI tool, ML training workload, etc.) pause and walk through
   alternatives before continuing. Record the description verbatim
   and any fit caveats in the scratchpad.

6. **D0.4 — Homepage controller.** Default = `HomepageController`.
   If the user picks a different name, validate it's a single
   PascalCase token. Record.

7. **D0.5 — API-only?** Record. If yes, downstream view/SCSS steps
   skip; downstream `rails-authentication` recommendation goes away.

8. **D0.6 — Devcontainers?** Record. If yes, warn about the
   `rails new --devcontainer --force` prompt storm before any
   Phase 1 step that triggers it.

Update Status to `Phase 0 complete, ready for Phase 1` and ask the
user if they're ready to continue.

## Phase 1 — Local bootstrap

Goal: working `bin/dev` rendering the default Rails page at
`localhost:3000` with the full gem stack configured and tests green.

1. **D1.1 — Detect OS / arch.** Run `uname -sm`, record in scratchpad's
   Detected environment section. No prompt.

2. **D1.2 — Ruby version manager** (`references/decision_points.md`).
   Skip the question if `ruby -v` already shows ≥ 4.0.5 from a
   non-system path. Otherwise ask, install per choice, confirm
   `ruby -v` matches `.ruby-version`.

3. **D1.3 — gh CLI** (`references/decision_points.md`). Ask, install
   if yes (walk through `gh auth login` interactively).

4. **D1.4 — Docker provider** (`references/decision_points.md`). Ask,
   install if needed, confirm `docker ps` works.

5. **D1.5 — Postgres setup** (`references/decision_points.md`). Ask.
   For the recommended "Docker pgvector" option, first **check for
   host-port collisions** with existing Postgres containers or a
   native Postgres install:

   ```bash
   docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Ports}}' | grep -iE 'postgres|pgvector' || true
   lsof -i :5432 -sTCP:LISTEN 2>/dev/null || true   # native postgres on 5432?
   ```

   Parse the host ports from the docker output (the `5433` in
   `0.0.0.0:5433->5432/tcp`) and the LISTEN sockets from `lsof`.
   Pick the lowest free host port starting at 5432 — usually 5432,
   5433, or 5434.

   **Then `AskUserQuestion`** with the candidate as the recommended
   option:

   - "Use port `<lowest-free>`" (Recommended)
   - "Pick a different port" — follow up; record verbatim.

   Mention in the question's context (description on the recommended
   option) that **`docker ps` only shows currently running
   containers**. Other rails-base projects on disk with stopped
   Postgres containers will reclaim *their* configured host port
   when restarted — collision happens at start time, not now. Picking
   a new free port avoids future stomps even if everything looks
   clear today.

   Then run the container with the chosen port (substituting D0.2's
   snake_case project name for `<myapp>`, D1.6's chosen major for
   `<MAJOR>`, and the chosen host port for `<HOST_PORT>`):

   ```bash
   docker run -d --name <myapp>-postgres-dev \
     -e POSTGRES_PASSWORD=postgres -p <HOST_PORT>:5432 \
     -v <myapp>-pgdata:/var/lib/postgresql pgvector/pgvector:pg<MAJOR>
   ```

   Record the chosen `<HOST_PORT>` in the scratchpad's Detected
   environment block — step 9 reads it to configure
   `config/database.yml`.

   Project-scoped container + volume names matter: a single Docker
   host frequently has multiple rails-base forks in dev, and a
   shared `pgdata` volume across them silently corrupts each
   other's databases. Use `pgvector/pgvector:pg18` even if pgvector
   isn't needed yet — costs nothing and avoids reinstalling later.
   TCP only (no Unix socket at `/tmp` in Docker). If Docker daemon
   isn't up, the chosen Docker provider probably needs launching.

6. **D1.6 — Postgres major version** (`references/decision_points.md`).
   Skip if D1.5 = sqlite / external. Ask only if user is on Docker
   or native Postgres. Default 18. If user picks a lower version,
   update `config/initializers/strong_migrations.rb`'s
   `target_version = N` to match.

7. **D1.7 — Image variant processor** (`references/decision_points.md`).
   Ask. **Before `bundle install`** in step 8, install the OS-level
   library for the chosen processor:

   - vips (recommended; rails-base ships `gem "ruby-vips"`): `brew
     install vips` (macOS) or `sudo apt-get install libvips` (Linux).
   - mini_magick: `brew install imagemagick` (macOS) or
     `sudo apt-get install imagemagick` (Linux). Also replace
     `gem "ruby-vips"` with `gem "mini_magick"` in the Gemfile, and
     add `config.active_storage.variant_processor = :mini_magick`
     to `config/application.rb`.

   The Dockerfile and `.github/workflows/ci.yml` already install
   `libvips`; if the user picks mini_magick, update both to install
   `imagemagick` instead.

8. **Project rename.** Phase 0's repo-state detection has already
   ensured the user is in their own fork (with their own git remote).
   This step replaces the `MyNewProject1` / `my_new_project_1` /
   `My New Project 1` placeholder names that `rails new` baked into
   rails-base when it was originally generated.

   First, find every occurrence to confirm scope:

   ```bash
   grep -rn "MyNewProject1\|my_new_project_1\|My New Project 1" . \
     --include="*.rb" --include="*.yml" --include="*.ru" \
     --include="*.json" --include="*.erb"
   ```

   Expected hits:
   - `config/application.rb` — `module MyNewProject1`
   - `config/database.yml` — `development:` `database:`, `test:`
     `database:`, `production:` `database:` + `username:`, and the
     `cache` / `queue` / `cable` production sub-DB entries
   - `config/cable.yml` — `channel_prefix:`
   - `app/views/pwa/manifest.json.erb` — `name` and `description`
   - `app/views/layouts/application.html.erb` — `<title>` fallback
     and `<meta name="application-name">` (uses the **Title Case**
     form, not CamelCase)

   Substitute using D0.2's captured forms:
   - `MyNewProject1` → CamelCase form
   - `my_new_project_1` → snake_case form
   - `My New Project 1` → Title Case form (human-readable)

   The `production:` block of `config/database.yml` still has separate
   `cache_db`, `queue_db`, `cable_db` entries. These are inert once
   Phase 3 step 11 installs the single-DB `connects_to` override (the
   override forces Solid Queue/Cache to use `:primary` regardless of
   what's declared in `database.yml`) and step 16's collapsed migration
   creates the tables in primary. You can delete them now or leave them
   as cosmetic dead code. Recommend deleting for clarity.

   **If D0.5 = API-only**: run `rails new . --api --force` here and
   walk the user through the conflict prompts. **If D0.6 =
   devcontainers**: run `rails new . --devcontainer --force` here
   (and `--api --force` together if also API-only). Both flag-storms
   are unavoidable — set expectations.

9. **Master key + credentials.** rails-base ships without a
   `credentials.yml.enc` (the master key is project-specific). Create
   fresh:

   ```bash
   EDITOR=vim rails credentials:edit
   ```

   (Substitute the user's preferred editor.) `master.key` is gitignored.
   Never commit.

   **Don't print the key.** Ask the user to open `config/master.key`
   themselves and copy it into 1Password, then confirm with an
   `AskUserQuestion` (choices: Yes / Other) before moving on. Printing
   it would put the key in the transcript, and this one is the most
   expensive to rotate later — it invalidates every open session once
   the site has real users. To confirm the file is non-empty without
   reading it: `test -s config/master.key && echo ok`.

10. **`.env` setup.** `cp .env.example .env`. Rename the `database:` keys
   in `config/database.yml` (`development:` and `test:`) from
   `my_new_project_1_*` to `<snake_name>_*`. Do NOT add `DATABASE_URL`
   to `.env` — dotenv-rails loads `.env` in both dev and test, and
   `DATABASE_URL` merges on top of `database.yml`, which would point
   `RAILS_ENV=test` at the dev DB. Connection params live in the
   `default: &default` block of `database.yml`. Other `.env` values
   stay blank until services come online in Phase 2.

   **If D1.5 picked a non-default host port (anything other than
   5432)**, add `port: <HOST_PORT>` to the `development:` AND `test:`
   blocks only — **NEVER** in `default:`. The production block uses
   Neon's standard 5432 over TLS, and a port override in `default:`
   silently inherits into production, causing connection timeouts at
   boot against the wrong port. (The same hazard applies to
   `host:`, but rails-base already keeps `host:` per-block for the
   same reason.)

11. **Configure gems.** Load the `rails-stack` skill and see its
    `references/gems.md` — covers pagy, flipper, mission_control-jobs,
    strong_migrations, sentry-rails, rack-attack, simplecov+webmock,
    database_consistency, resend, aws-sdk-s3, foreman. Each has its own
    quirk; don't shortcut.

12. **Wire up rails_semantic_logger.** Three files. See
    `references/semantic_logger_setup.md`. Copy
    `references/semantic_logger.rb` to
    `config/initializers/semantic_logger.rb` verbatim — the frozen-
    exception replacement pattern matters.

13. **Replace stock rack_attack initializer.** Copy
    `references/rack_attack.rb` to `config/initializers/rack_attack.rb`,
    replacing whatever rack-attack shipped with. Login/signup throttles
    are deferred to the rails-authentication skill.

14. **`bin/dev` + `Procfile.dev`** (foreman). See the `rails-stack`
    skill's `references/gems.md` § foreman. The `-p 3000` flag is
    mandatory on macOS. **Skip if
    D0.5 = API-only** (no dartsass to watch — the default `bin/rails
    server` is sufficient).

15. **SCSS housekeeping.** **Skip entirely if D0.5 = API-only.**
    rails-base already ships `application.scss` (not `.css`),
    `app/assets/builds/.keep`, and the correct glob form in
    `.gitignore` (`/app/assets/builds/*` + `!/app/assets/builds/.keep`).
    Verify with `ls app/assets/stylesheets/application.scss
    app/assets/builds/.keep` and `git check-ignore -v
    app/assets/builds/.keep` (the second should report "not ignored"
    — the `.keep` exception is operative). If any of these are
    missing or wrong, fix.

16. **Solid stack install.** Generate the config files and `bin/jobs`
    runner for Solid Queue, Solid Cache, and Solid Cable. rails-base
    ships the gems but not the generated artifacts — running the
    installers is more robust against future Rails / Solid-* upgrades
    than baking the artifacts into rails-base.

    ```bash
    bin/rails solid_queue:install
    bin/rails solid_cache:install
    bin/rails solid_cable:install
    ```

    Each installer creates:
    - A schema file at `db/queue_schema.rb` / `db/cache_schema.rb` /
      `db/cable_schema.rb` (Solid-* ≥ 1.0; older versions wrote real
      migrations under `db/migrate/`).
    - A config file at `config/queue.yml` / `config/cache.yml` /
      `config/cable.yml` (Solid Cable replaces the stock one).
    - `bin/jobs` (Solid Queue only — the worker runner).

    **Then collapse the three schema files into one migration against
    primary.** The schema files are written assuming separate
    queue/cache/cable databases, but this project is single-DB. Without
    this step, `db:migrate` doesn't load them, the tables never get
    created, and `bin/jobs` crashes on `PG::UndefinedTable:
    solid_queue_processes` the moment foreman tries to boot it in
    step 18.

    ```bash
    rails g migration CreateSolidQueueCacheAndCableTables
    ```

    In the generated migration's `change` method, paste the contents of
    each `db/*_schema.rb` file's `ActiveRecord::Schema.define do … end`
    block (the `create_table` and `add_index` lines, in order:
    queue → cache → cable). Then delete `db/queue_schema.rb`,
    `db/cache_schema.rb`, and `db/cable_schema.rb`. Step 16's
    `db:migrate` will pick the migration up against primary.

    **Don't skip the cable block — it's the one that's silently masked.**
    `config/cable.yml` uses `adapter: async` in development, which never
    touches `solid_cable_messages`, so a missing cable table passes every
    local check and a green spec suite. Production uses `adapter:
    solid_cable`, and the first Turbo Stream / Action Cable
    subscribe-or-unsubscribe 500s with `PG::UndefinedTable: relation
    "solid_cable_messages" does not exist` (raised from
    `SolidCable::Message.maximum(:id)` on `/cable`). Queue is more
    forgiving — a missing `solid_queue_processes` crashes `bin/jobs` at
    boot in step 18, so you catch it locally; cable you won't.

    After `db:migrate`, confirm all three landed:
    `rails runner 'p ActiveRecord::Base.connection.tables.grep(/^solid_/)'`
    should list `solid_queue_*`, `solid_cache_entries`, and
    `solid_cable_messages`.

    Phase 3 step 11 still adds a single-DB `connects_to` override in
    `application.rb` — that's what keeps production routing
    Solid Queue/Cache at primary instead of the (cosmetic) `queue_db`/
    `cache_db`/`cable_db` entries in `database.yml`'s `production:`
    block. The tables themselves are already there by then.

17. **Database create + extensions.**

    ```bash
    rails db:create
    rails runner "ActiveRecord::Base.connection.execute('CREATE EXTENSION IF NOT EXISTS vector')"
    rails db:migrate
    ```

    Skip the `CREATE EXTENSION vector` line if D1.5 = sqlite.

18. **Smoke test.** `bin/dev` (or `bin/rails server` if API-only) →
    http://localhost:3000 should render the default Rails welcome
    page (the launch gate, homepage controller, and root route
    don't get wired up until Phase 3). `bundle exec rspec` should
    be green.

Mark Phase 1 complete in the scratchpad with the date.

## Phase 2 — Service signups

Goal: accounts created and credentials in hand for Hetzner, Neon,
Cloudflare, Sentry, BetterStack, Resend, R2, and ghcr.io.

See `references/services_signup.md` for per-service detail.

### First action — brief the user on credentials

Phase 2 is where every credential in the project gets created, and
several of these dashboards show a value exactly once. Tell the user
how to handle them **before the first signup**, not per-credential as
each one appears. A warning that arrives with the credential is too
late to prevent the paste it exists to prevent.

Say something close to this, in your own words:

> Before we start creating accounts: some of these steps will show you
> a credential exactly once. **Don't paste any of them into this chat**
> — save it to your password manager and just tell me it's saved. I
> only need the name, never the value.
>
> Some values that *look* secret aren't, and I'll write those to `.env`
> myself without asking: the Sentry DSN, your Cloudflare account ID,
> bucket names, endpoints, and hostnames. If I don't ask you for
> something, you don't need to volunteer it.
>
> If a real secret does end up in the chat, say so — the fix is to
> rotate it, and right now that is much cheaper than it sounds, because
> nothing is deployed yet.

The last paragraph is the point of doing this up front: the user
learns the recovery path while every credential is still trivially
regenerable, rather than mid-incident. Recovering from a pasted
BetterStack source token, for example, means deleting the log source
and creating a new one — which also changes the ingesting host, so
`.kamal/secrets`, the scratchpad, and the Phase 4 verification steps
all have to be redone.

Then follow `references/services_signup.md` § "Secret handling" for
every credential: public values go straight into `.env` with no prompt,
real secrets get the `AskUserQuestion` confirmation gate. Don't prompt
on public values — a confirmation habit built on non-secrets is what
makes the real prompt ineffective.

**Before anything else in this phase**, ask **D2.1 — service opt-outs**
(see `references/decision_points.md`). Record the answer in the
scratchpad. Each skip changes what Phase 3 needs to configure.

### How Phase 2 actually works

Most of Phase 2 is the user clicking around in browser dashboards (and
Claude waiting). **Don't parallelize the human's attention** — even
when several services are theoretically independent, asking the user
to manage two browser flows at once means both get done badly. The
team-lead does Phase 2 in two distinct passes:

**Pass A — sequentially walk the user through every browser-side
action**, one service at a time, gathering all the credentials and
URLs into the scratchpad as they come. Order this so prerequisites
come first (Hetzner / Neon / Cloudflare must exist before Phase 3 can
reference them), then the rest. For each service, read its section in
`references/services_signup.md` aloud to the user, wait for them to
complete the click-path, and confirm the answer goes into the right
scratchpad slot.

**Pass B — once every browser-side answer is in the scratchpad**,
*then* spawn an agent team for the file-side work that's actually
parallelizable: writing the credentials into `.env`, creating
`config/storage.yml` stanzas from R2 answers, etc. Those edits don't
need the user's attention and can run concurrently. (For most projects
Pass B is small enough that the team-lead just does it inline — only
spawn a team when there's enough independent work to justify the
setup cost.)

### Sequence

1. **Hetzner Cloud** — VM provisioned, IP in hand, SSH key
   `id_<snake_name>_production_deploy` generated, pubkey on VM. Initial
   firewall state (80/443 open to world) — see `references/firewall.md`.

   **Immediately after the VM IP is captured**, prompt the user to add
   the two A records at their current registrar — `@` and `www`, both
   pointing at the VM IP. This is required for Phase 4's `kamal setup`
   (Let's Encrypt HTTP-01 needs a working A record), and propagation
   can take 5–30 min on Squarespace and several hours on some
   registrars. Doing it now means propagation runs in parallel with
   the rest of Phase 2 and all of Phase 3 — no idle waiting at Phase
   4. See `references/cloudflare_dns.md` § "Adding records at the
   current registrar (Phase 2)" for the per-record detail (including
   the registrar-defaults cleanup walkthrough — F6) and the apex-email
   caveat. Confirm propagation with `dig @1.1.1.1 <domain> +short`
   before declaring this step done — but the user can move on to step
   2 immediately; the dig check happens later, async.

2. **Neon Postgres** — project in us-east-1, pgvector enabled, both the
   pooled `DATABASE_URL` and unpooled `DATABASE_URL_NEON_UNPOOLED`
   captured.
3. **Cloudflare** — site added, nameservers noted. Don't update the
   registrar yet (Phase 4).
4. **Sentry** — project created, DSN captured.
5. **BetterStack** — log source created, source token captured. (And
   optionally an OTel source if Phase 3 step 10 will use it.)
6. **Transactional email (per D2.2)** — Resend or Brevo: domain
   added, SPF/DKIM/DMARC (and MX, for Resend) records captured for
   Phase 4 Cloudflare DNS setup, secret captured. Per
   `services_signup.md`, the DNS records can be added at the current
   registrar **now** so propagation runs in parallel with the rest
   of Phase 2/3. Brevo has order-sensitive signup quirks — read its
   section in `services_signup.md` before starting the click-path.
7. **Cloudflare R2** — two buckets created, API token created.
8. **ghcr.io** — **classic** PAT created (not fine-grained — those don't
   work for ghcr.io at all). Scope: `read:packages`. Note: the Phase 4
   laptop-side first `kamal setup` push needs `write:packages` briefly —
   see `services_signup.md` § ghcr.io for the two patterns (regen-after,
   or one-shot write PAT). GHA push uses the built-in `GITHUB_TOKEN`
   via `permissions: packages: write` in `ci.yml` — no GHA secret to
   manage.

Per-service detail in `references/services_signup.md`. Skip any
service the user opted out of at D2.1.

After all answers are in the scratchpad, do the file-side parallel
work (if any) and mark Phase 2 complete with the date.

## Phase 3 — Production configuration

Goal: every config file (`deploy.yml`, `storage.yml`, `production.rb`,
`Dockerfile`, hooks, middleware) ready for `kamal setup`.

1. **`config/deploy.yml`.** Copy `references/deploy_yml_template.yml`,
   substitute MYAPP/GITHUB_USERNAME/IP/DOMAIN.

2. **`.kamal/secrets`** (laptop-only, gitignored). For admin commands.
   Every name in `env.secret` must appear, even blank — `kamal setup`
   fails otherwise.

   ```
   KAMAL_REGISTRY_PASSWORD=<ghcr-classic-PAT, write:packages for first kamal setup; rotate to read:packages after>
   RAILS_MASTER_KEY=<from config/master.key>
   DATABASE_URL=
   SENTRY_DSN=
   RESEND_API_KEY=          # or BREVO_SMTP_KEY per D2.2
   AWS_ACCESS_KEY_ID=
   AWS_SECRET_ACCESS_KEY=
   CLOUDFLARE_ACCOUNT_ID=
   ```

   Write the file with **names and blank values only**, then ask the
   user to fill in the real secrets from 1Password. You can fill in the
   public values yourself (`bin/secrets set SENTRY_DSN=... .kamal/secrets`,
   same for `CLOUDFLARE_ACCOUNT_ID`). Confirm the result without
   reading it: `bin/secrets names .kamal/secrets` lists what's present,
   and `bin/secrets check NAME .kamal/secrets` reports whether each one
   actually has a value.

3. **`config/storage.yml`.** Append the `cloudflare:` stanza from
   `references/storage_yml_r2.yml`. Keep the existing `test:` and
   `local:` Disk entries.

4. **`config/environments/production.rb`.** Apply
   `references/production_rb_snippets.rb`: Resend mailer,
   `active_storage.service = :cloudflare`, `asset_host`, `assume_ssl`,
   `force_ssl` with `/up` exclusion, `config.hosts` with subdomain
   regex, `host_authorization` with `/up` exclusion. Delete the default
   Rails `log_tags` / `config.logger` lines (replaced by
   semantic_logger). Delete the commented-out `smtp_settings` block.

5. **`config/environments/development.rb`.**
   - `config.action_mailer.delivery_method = :letter_opener`
   - `config.active_storage.asset_host = "https://pub-<hash>.r2.dev"`
     (the dev bucket's Public Development URL).

6. **Dockerfile patches.** See `references/dockerfile_patches.md` —
   sets `RUBY_VERSION` to match `.ruby-version`, prepends
   `DATABASE_URL=postgresql://dummy` to the precompile step, and runs
   `dartsass:build` explicitly.

7. **`.kamal/hooks/post-deploy`.** Copy `references/post-deploy.sh` to
   `.kamal/hooks/post-deploy` and `chmod +x`. Idempotently installs
   `unattended-upgrades` and applies the Vector log filter that drops
   kamal-proxy port-80 noise. Generic — nothing project-specific in
   the script.

8. **`app/middleware/cloudflare_real_ip.rb`.** Copy
   `references/cloudflare_real_ip.rb` verbatim. Then in
   `config/application.rb`:

   ```ruby
   require_relative "../app/middleware/cloudflare_real_ip"
   config.middleware.insert_before ActionDispatch::RemoteIp, CloudflareRealIp
   ```

   This middleware is **not optional** — rack-attack's IP throttling
   keys off `request.remote_ip`, which without this middleware reflects
   Cloudflare's IP for every request. The Hetzner firewall 443→CF rule
   makes the unconditional `CF-Connecting-IP` trust safe.

9. **Launch-gate plumbing.** See `references/launch_gate.md`.

   First, generate the homepage controller (D0.4's chosen name —
   substitute below):

   ```bash
   bin/rails generate controller <ChosenName> coming_soon
   ```

   This creates `app/controllers/<chosen_name>_controller.rb` with a
   `coming_soon` action, `app/views/<chosen_name>/coming_soon.html.erb`,
   and a route stub. In `config/routes.rb` add (or replace any existing
   placeholder root):

   ```ruby
   root "<chosen_name>#coming_soon"
   ```

   Then auto-derive `:f<YYYYMM>_launched` from the current month, add
   the `enforce_launch_gate` before_action to ApplicationController per
   `references/launch_gate.md`, and write a minimal placeholder into
   `app/views/<chosen_name>/coming_soon.html.erb`. Don't design the
   page — the user will iterate later. Bare `<h1>Coming soon</h1>` is
   fine. Record the flag name in the scratchpad.

10. **Optional: BetterStack OpenTelemetry**. If using OTel for Rails
    traces or AI Gateway spans (see `references/betterstack_otel.md`),
    add the gems, initializer, env vars to `.env`/`deploy.yml`, and
    configure the CF AI Gateway exporter in the CF dashboard. Skip if
    not wanted now — easy to add later.

11. **Solid Queue / Solid Cache / Solid Cable single-DB — THREE
    coordinated edits.** The installer-generated config files assume
    separate `queue` / `cache` / `cable` databases. Any one of them
    left in its installer-default state silently conflicts with the
    `application.rb` override and causes
    `ArgumentError: You can only specify one of :database, :databases,
    or :connects_to` at production env load — caught by Docker
    `assets:precompile`, but only **after** the 5-minute bundle
    install completes. Slow failure mode; do all three edits at once.

    **(a) `config/application.rb`** — single-DB connects_to overrides:

    ```ruby
    config.solid_queue.connects_to = { database: { writing: :primary, reading: :primary } }
    config.solid_cache.connects_to = { database: { writing: :primary, reading: :primary } }
    ```

    Must be in `application.rb`, NOT environment files — env files
    load after, and an environment-level setting will be silently
    re-overridden by the gem default of separate queue/cache databases.

    **(b) `config/cache.yml`** — under the `production:` block,
    **delete the `database: cache` line**. The installer adds it; it
    conflicts with the application.rb override above.

    **(c) `config/cable.yml`** — under the `production:` block,
    change `writing: cable` to `writing: primary` (the installer
    writes `connects_to: { database: { writing: cable } }` —
    `writing:` must read `primary` for the single-DB story to be
    consistent).

    Tables themselves already exist in primary as of Phase 1 step 16
    (the collapsed `CreateSolidQueueCacheAndCableTables` migration). No
    schema-load step is needed here.

12. **If BetterStack OTel is enabled, bump SolidQueue polling intervals
    in `config/queue.yml`** to `dispatchers.polling_interval: 10` and
    `workers.polling_interval: 2` (from Rails 8 defaults of 1 s and
    0.1 s respectively). Polling spans alone exhaust the 1 GB/month
    free tier in days. **Skip this step if the project ships no OTel
    spans** — there is nothing to save, and the Rails defaults give
    better job latency.

    Trade-off is latency: workers wake up to 2 s late, dispatchers up
    to 10 s late. Fine for async work; can be addressed with a
    dedicated `interactive`-queue worker block for hot-path jobs.

    **This does not reduce Neon compute costs.** Neon bills compute
    size × time not suspended, not queries, and any Solid trio poller
    keeps the compute awake at any interval. See
    `references/betterstack_otel.md` § "What this does not fix: Neon
    compute" for what does.

    Plan to walk the intervals back toward Rails defaults if the
    project ever moves to a paid BetterStack tier — keep the matching
    `DroppingSpanProcessor` filter though, it's cheap and keeps
    dashboards readable on any tier.

    See `references/betterstack_otel.md` § "Keeping OTel volume under
    the free-tier ceiling" for full rationale, the per-queue split
    pattern, the tier-by-tier interval table, and the initializer-side
    `DroppingSpanProcessor`.

Mark Phase 3 complete in the scratchpad.

## Phase 4 — DNS, SSL, kamal setup

Goal: site reachable at `https://yourdomain.com/` over HTTPS.

This phase has TWO DNS steps. First DNS at the registrar pointing
direct-to-VM (so `kamal setup` can fetch a Let's Encrypt cert), then
DNS migrated to Cloudflare with proxying enabled. Don't try to skip the
direct-to-VM step — Cloudflare's proxy can't sit in front of an origin
that doesn't have a working cert yet.

1. **Verify the A records added in Phase 2 are resolving.** The two
   records (`@` and `www` pointing at the VM IP) should have been
   added at the registrar at the end of Phase 2's Hetzner step. Sanity
   check:

   ```bash
   dig @1.1.1.1 yourdomain.com +short
   dig @1.1.1.1 www.yourdomain.com +short
   ```

   If either is empty or returns the wrong IP, the user either skipped
   the Phase 2 sub-step or the registrar UI silently dropped the
   record (some registrars do — re-check before retrying). Don't
   proceed to step 2 until both return the VM IP.

2. **Pre-`kamal setup` checklist.** Confirm before running:
   - [ ] VM provisioned, SSH pubkey in `authorized_keys`
   - [ ] `config/deploy.yml` complete
   - [ ] `.kamal/secrets` complete (every `env.secret` name present, even blank) —
     `bin/secrets names .kamal/secrets`, then `bin/secrets check NAME .kamal/secrets`
     for each one that must actually have a value by now
   - [ ] ghcr.io PAT works locally (`echo $KAMAL_REGISTRY_PASSWORD | docker login ghcr.io -u GITHUB_USERNAME --password-stdin`)
   - [ ] DNS resolves to VM IP
   - [ ] **All Phase 3 work is committed** — Kamal 2 builds from a
     `git clone` of HEAD, not the working tree (see step 3 below).
     `git status` should be clean. Gate this with an explicit
     AskUserQuestion per Behavior reminders.

3. **`kamal setup`.** Installs Docker on VM, builds + pushes image,
   brings up app. kamal-proxy fetches the LE cert via HTTP-01.

   Redirect output to a timestamped log file; the run takes 8–15 min
   and can fail late (gem install, asset precompile, LE cert fetch).
   `| tail -N` loses the upstream context where the actual failure
   originated.

   ```bash
   mkdir -p tmp
   bundle exec kamal setup > tmp/kamal_setup_$(date +%Y%m%d_%H%M%S).log 2>&1 &
   ```

   `tail -f tmp/kamal_setup_*.log` from a second terminal to watch
   live. On failure, read the full log; don't re-run. Apply the same
   redirect to any `kamal` retry during bring-up.

   Once `kamal setup` has succeeded once, subsequent `kamal deploy`
   runs are short enough to attach to the terminal normally.

   If retries keep failing identically, see the `rails-stack` skill's
   `references/local-dev-troubleshooting.md` § "kamal setup keeps
   failing with the same error" — the most likely cause is uncommitted
   edits not reaching Kamal's git-clone build context.

4. **Install Vector** (BetterStack log forwarder) on the VM. SSH in:

   ```bash
   curl -sSL https://telemetry.betterstack.com/setup-vector/docker/$SOURCE_TOKEN \
     -o /tmp/setup-vector.sh && bash /tmp/setup-vector.sh
   usermod -a -G docker vector
   systemctl restart vector
   ```

   Vector exit 78 = config invalid, usually because Docker isn't
   running yet. Fix: `systemctl start docker && systemctl restart vector`.
   The post-deploy hook augments Vector's config on every subsequent
   deploy.

5. **Move DNS to Cloudflare.** See `references/cloudflare_dns.md`:
   add domain to CF, update nameservers at registrar, recreate A
   records grey-cloud first, confirm site still works, flip to
   orange-cloud (Proxied), set SSL/TLS → **Full (strict)**, and add the
   session-cookie cache-bypass rule (so authenticated users don't get
   edge-cached anonymous responses).

6. **Tighten Hetzner firewall.** Lock 80 and 443 to Cloudflare IP
   ranges. See `references/firewall.md`. This is the load-bearing step
   for `CloudflareRealIp`.

7. **Custom domain on R2 prod bucket** (optional but recommended).
   Attach `assets.yourdomain.com` to the prod R2 bucket via CF
   dashboard → R2 → bucket → Settings → Custom Domains. Update
   `production.rb` `active_storage.asset_host` to match.

8. **R2 CORS** (only if JS will fetch assets — Three.js TextureLoader,
   etc.). Skip unless needed. `<img>` tags don't trigger CORS.

Mark Phase 4 complete in the scratchpad.

## Phase 5 — CI/CD via GitHub Actions

Goal: `git push origin main` triggers CI → on green, auto-deploy via
Kamal.

1. **Verify `.github/workflows/ci.yml`** — already shipped in
   rails-base. Confirm the `deploy` job has `environment: production`
   at the job level. Without it, the job can't see environment-scoped
   secrets and Kamal will fail to push to the registry.

   The `lint` job also runs `bin/rails zeitwerk:check` (with
   `SECRET_KEY_BASE_DUMMY=1`, no DB) — a fast, isolated eager-load of
   every autoload path that catches file/constant naming and
   missing-namespace mismatches in seconds, before they surface as a
   confusing rspec boot error in the `test` job. It's spec-independent
   (covers files no spec loads) and survives `eager_load`/`CI`-var
   drift that the test job's implicit eager-load relies on. If an
   initializer opens a DB connection or reads encrypted credentials at
   boot, the step may need guarding or a real `RAILS_MASTER_KEY`.

2. **Add GitHub secrets.** Repo → Settings → Secrets → Actions →
   Environments → production. See `references/github_secrets.md` for
   the full list (9 secrets: 4 deploy-required, 5 app-required).

3. **Branch protection** (optional, requires GitHub Team/Enterprise as
   of 2026-04). See `references/github_secrets.md` § Branch protection.

4. **Associate the ghcr.io package with this repo.** Phase 4's
   `kamal setup` pushed the image from the laptop, which created the
   container package under the user's account (or org). ghcr.io
   applies a **first-push association rule**: a package gets attached
   to whichever repo (if any) the first push originated from. Laptop
   pushes don't carry a repo identity, so the package starts with no
   repo association — and **GHA's `GITHUB_TOKEN` cannot push to a
   package that isn't associated with the workflow's own repo**, even
   with `packages: write` granted. Without this step, step 5 below
   fails with a 403 from the registry.

   Walk the user through the manual association:

   1. Open `https://github.com/users/<GITHUB_USERNAME>/packages/container/<myapp>/settings`
      (or `/orgs/<ORG>/...` if pushed under an org).
   2. Scroll to **"Manage Actions access"** (lower on the page).
   3. **Add Repository** → pick this project's repo → access level
      **Write**.

   Optional alternative for projects starting fresh: skip the
   laptop-side `kamal setup` push entirely and let GHA do the very
   first push. That avoids the association mismatch but is much
   harder to debug if it fails (no interactive feedback), so the
   recommended path remains laptop-first-then-associate.

5. **Trigger first GHA deploy.** The user pushes a trivial commit to
   `main` from his laptop. Watch the GHA Actions tab. CI should run
   `scan_ruby`, `lint`, `test`, `system-test`, then `deploy`. Kamal
   logs in the deploy job show image build + push + container restart
   on the VM.

   **Reminder**: Claude doesn't push. End-of-phase here = "ready for
   you to commit and push."

6. **Token hygiene — rotate laptop PAT + audit orphans.** Once GHA has
   successfully pushed at least once via the built-in `GITHUB_TOKEN`,
   the laptop no longer needs `write:packages`. Two cleanups now:

   **(a) Rotate the laptop PAT to read-only.** The Phase 4 first-push
   PAT had `write:packages` (and possibly `read:packages`); GHA now
   does all the pushing. But the laptop *still* needs the PAT —
   `kamal app exec`, `kamal app logs`, `kamal app console` etc. all
   perform a defensive `docker login ghcr.io -u USER -p $KAMAL_REGISTRY_PASSWORD`
   before SSHing to the VM. An empty `KAMAL_REGISTRY_PASSWORD` yields
   `flag needs an argument: 'p' in -p`. So the right end-state is the
   smallest credential possible:

   - GitHub → Settings → Developer settings → Personal access tokens
     → Tokens (classic) → regenerate the existing token with **only
     `read:packages`** ticked (drop `write:packages` and anything
     else). Same token slot, narrowed scope.
   - Update `.kamal/secrets` with the new value. Update 1Password.

   The user can alternatively delete the laptop PAT entirely if they
   accept losing ergonomic `kamal app *` from the laptop — most
   admin commands have an SSH-direct equivalent. Flag the tradeoff;
   default is rotate-don't-delete.

   **(b) Audit orphaned classic PATs on GitHub.** Phase 4's trial-
   and-error during `kamal setup` (read-only PAT initially failed,
   regenerate with write, etc.) often leaves multiple `*-ghcr-pull`
   variants alive on GitHub even though only the current one is
   referenced from `.kamal/secrets` + 1Password. Visit
   `https://github.com/settings/tokens` and **delete every classic
   PAT that isn't the current laptop PAT**. Easy to defer; easy to
   forget; cheap to do now.

   **(c) (Optional, separate from PATs) — delete the
   `KAMAL_REGISTRY_PASSWORD` GHA secret** if one was created during
   trial-and-error and then orphaned. Since GHA now uses
   `GITHUB_TOKEN`, the secret is dead weight. `gh secret list
   --env production` to inspect; `gh secret delete KAMAL_REGISTRY_PASSWORD
   --env production` to remove.

   **(d) Rotate anything that was ever printed.** If any secret from
   this setup was shown in a terminal, a transcript, a screenshot, or a
   pasted log, rotate it now rather than reasoning about who might have
   seen it. Ask the user directly — they may remember a paste you don't
   have in context any more. This is the last cheap moment: the site
   isn't live, so every credential here can still be regenerated
   without user-visible consequences.

   **Reminder**: Claude doesn't push. End-of-phase here = "ready for
   you to commit and push."

Mark Phase 5 complete in the scratchpad.

## Phase 6 — Verify + handoff

Goal: production smoke-tested, monitoring confirmed, scratchpad deleted,
user pointed at the right next-step skill.

1. **Smoke test.**
   - `https://yourdomain.com/` renders the coming-soon page (launch
     flag still off).
   - `curl https://yourdomain.com/up` returns 200.
   - Trigger a Sentry test event:
     `kamal app exec -i 'bundle exec rails runner "1/0"'` — confirm in
     Sentry within seconds.
   - Confirm BetterStack is receiving logs from the VM. Check that
     kamal-proxy port-80 noise is filtered (it should NOT show up; the
     post-deploy hook installed the filter).
   - Send a test email via the Resend mailer — letter_opener proves
     dev wiring; a real mailer in prod (e.g. via `kamal app exec rails
     runner`) proves Resend.
   - Confirm `request.remote_ip` reflects the real client IP, not a
     Cloudflare range.
     `kamal app exec -i 'bundle exec rails runner "Rails.logger.info ENV[\"REMOTE_ADDR\"]"'`
     and check BetterStack — but the more direct check is to hit the
     site from a known IP and look at the Sentry breadcrumb or
     BetterStack log line.

2. **Production checklist.** Walk through these one by one:
   - [ ] `force_ssl`, `assume_ssl` enabled, `/up` excluded
   - [ ] `config.hosts` set, `/up` excluded from host_authorization
   - [ ] `default_url_options` host set in production.rb
   - [ ] Default Rails `log_tags` / `config.logger` lines DELETED
   - [ ] SMTP comment block removed
   - [ ] Sentry test event observed; Sentry alerts enabled
   - [ ] BetterStack receiving logs; log alerts configured
   - [ ] Vector log filter applied (post-deploy hook ran cleanly)
   - [ ] R2 upload works (use `r2-upload` skill to test)
   - [ ] Hetzner firewall 80/443 locked to CF IPs
   - [ ] Uptime monitor configured (BetterStack `/up`)
   - [ ] Test email delivery via Resend in production
   - [ ] (If using OTel) BetterStack receiving Rails OTel traces and CF
     AI Gateway spans (see `references/betterstack_otel.md`)
   - [ ] (If pghero wanted) mount `PgHero::Engine` at `/pghero` in
     routes, behind auth
   - [ ] rack-attack rate limits appropriate for expected traffic
   - [ ] `rails db:seed` run if needed
   - [ ] App/domain references consistent across **all** of these:
     - `config/database.yml` — database name
     - `config/application.rb` — `semantic_logger.application`
     - `config/deploy.yml` — `service`, `image`, `proxy.host`
     - `config/environments/production.rb` — `default_url_options` host,
       `config.hosts`, `asset_host`
     - `.env` (and the equivalent `.env.example`) — `DATABASE_URL`,
       `AWS_BUCKET`
     - GitHub Actions secrets — all production env vars
     - Cloudflare R2 — bucket names
     - Sentry — project slug
     - Neon — database name

3. **Fold durable decisions into CLAUDE.md proper, and rewrite the
   aspirational sections in present tense.** Three related edits:

   **(a) Add a `## Project` section** near the top of CLAUDE.md
   (immediately after the level-1 title, before `## Quick Commands`),
   carrying D0.3's free-form project description verbatim. This is
   what every future Claude session will read first to know what the
   project is. Example:

   ```markdown
   ## Project

   A meal-planning tool for families — weekly menu drafts,
   shopping-list export, calendar invites.
   ```

   **(b) Add a `## Project environment` section** capturing the
   durable scratchpad answers (Ruby version manager, Docker provider,
   Postgres setup, services in use, API-only or not, devcontainers or
   not, homepage controller name, frontend aesthetic if chosen):

   ```markdown
   ## Project environment

   Captured from rails-setup on YYYY-MM-DD.

   - Ruby 4.0.5 via rbenv
   - Docker Desktop (postgres-dev container, pgvector image, PG18)
   - Full default service stack (Hetzner, Neon, Cloudflare, Sentry,
     BetterStack, Resend, R2, ghcr.io)
   - Full-stack Rails (server-rendered views + Hotwire)
   - Homepage controller: HomepageController
   - Aesthetic: clean utilitarian (see docs/STYLEGUIDE.md)
   ```

   Note deviations from defaults explicitly.

   **(c) Rewrite the `## Stack (TARGET — aspirational ...)` /
   `## Notable Gems (TARGET)` / `## Third-Party Services (TARGET ...)`
   sections in present tense**, removing the "(TARGET — aspirational
   until rails-setup is complete)" qualifier and the explanatory
   blockquote at the top of `## Stack`. By this point everything in
   those sections is actually wired up (or has been opted out — in
   which case **delete** the relevant gem/service line entirely rather
   than leaving "this would be there if you wanted it" prose). The
   sections become an accurate inventory of what the project actually
   runs.

4. **Optional: frontend design aesthetic + styleguide.** Skip if
   D0.5 = API-only.

   This is **D6.1** — see `references/decision_points.md`. Ask the
   user to pick a starting aesthetic from the four presets (clean
   utilitarian, editorial, warm/handcrafted, dark futurist) or
   describe their own. The aesthetic doesn't have to be final; it
   has to be coherent enough that future Claude sessions can read
   and respect it.

   Once the user picks, **invoke the `frontend-design:frontend-design`
   skill** with the aesthetic choice as input. That skill is built
   for distinctive, production-grade design output; this skill
   should not try to write tokens / typography scales / button
   variants longhand. The output artifacts:

   - `docs/STYLEGUIDE.md` — semantic color tokens, surface system,
     typography roles, button variants with surface dependencies,
     link styles per context, form elements, a "what not to do"
     list. Modeled on the kind of styleguide a serious frontend
     team would author by hand.
   - `app/assets/stylesheets/_tokens.scss` — the actual SCSS
     custom-property declarations.
   - `app/assets/stylesheets/_app.scss` — skeleton with the
     button-variant block (each variant carrying an inline
     surface-dependency comment so the styleguide's surface contract
     is enforced at the code level too).
   - `application.scss` — `@use` lines wiring the partials.
   - Optional: restyle the bare `<h1>Coming soon</h1>` placeholder
     from `references/launch_gate.md` using the new aesthetic, as a
     working proof-of-concept that the styleguide actually works.

   Add to CLAUDE.md a one-line reference under the existing project
   sections: **"When touching SCSS or building new UI, load
   `docs/STYLEGUIDE.md` first."** Record the aesthetic choice in the
   scratchpad's Decisions log (durable — will be folded into
   CLAUDE.md proper).

   If user picks "skip — I'll add a styleguide later," that's fine.
   Add a follow-up reminder under handoff in step 5.

5. **Handoff.** Tell the user:
   - Use `/deploy-and-verify` for ongoing deploys + post-deploy health
     checks.
   - Use `/r2-upload` when uploading static binary assets (skip if
     D2.1 skipped R2).
   - Use `/ai-features` to wire up Anthropic / AI Gateway later.
   - Use `/rails-authentication` to add auth — but **skip if D0.5 =
     API-only**, since that skill builds a cookie-based 3-stage signup
     flow that doesn't apply to API-only projects.
   - (If user skipped step 4 styleguide) Recommend revisiting it
     before building real frontend features — load
     `frontend-design:frontend-design` and the D6.1 options from
     `decision_points.md`. The longer the project goes without an
     intentional styleguide, the more inconsistent the accreted CSS
     gets.
   - **Raise `SimpleCov.minimum_coverage`** in `spec/rails_helper.rb`
     once real code accumulates. Starts at 0 from rails-base; bump to
     40 once there are a handful of models/controllers, 80–90 once
     the app is real.
   - **Add `strict_loading`** once query counts start mattering. Bullet
     ships on by default and is enough early; Rails' built-in
     `strict_loading` is the next step and needs no gem. Turn it on per
     model or per association, not globally. See the `rails-stack`
     skill, `references/gems.md` § "N+1 detection: bullet now,
     strict_loading later".
   - **DELETE the `## /rails-setup scratchpad — DELETE AFTER LAUNCH`
     section from CLAUDE.md.** Remind explicitly.
   - **This skill has done its job and can be deleted** — `rm -rf
     .claude/skills/rails-setup` — once the scratchpad is gone and the
     Stack sections in CLAUDE.md are rewritten in present tense.
     Everything that stays true about the running app lives in
     `rails-stack` (configuration facts, gem wiring, local-dev
     troubleshooting) and in the other topic skills. Deleting it is
     optional; keeping it costs nothing but a directory. What matters
     is that nobody goes looking here for durable answers.

Mark Phase 6 complete in the scratchpad — and then delete the
scratchpad. The skill is done.

## When NOT to use this skill

- The project is Rails < 8 (the Solid stack and Kamal 2 conventions don't
  apply).
- The project already has production wired up — use `/deploy-and-verify`
  for ongoing work.
- The project doesn't follow this skill's stack (e.g. uses Heroku, AWS
  RDS, Tailwind, or Devise) — this skill is opinionated to Hetzner +
  Neon + Cloudflare + R2 + Resend + dartsass + Rails 8 auth.

(Note: API-only is **not** in this list — D0.5 explicitly handles that
branch. Same for devcontainers, D0.6.)

## Reference files

Gem configuration and local-dev troubleshooting live in the **`rails-stack`**
skill, not here — they stay useful after setup is finished, and this skill
gets deleted once the site is live. Load `rails-stack` for steps 11 and 14.

- `references/decision_points.md` — **the catalog of AskUserQuestion calls** (Phase 0 + Phase 1 + Phase 2); load this whenever a decision point is reached
- `references/drift_audit.md` — token-set + grep recipe; load at end of every phase and on every resume
- `references/scratchpad_template.md` — CLAUDE.md scratchpad format
- `references/services_signup.md` — Phase 2 per-service detail
- `references/firewall.md` — Hetzner firewall states
- `references/cloudflare_dns.md` — DNS migration to Cloudflare
- `references/semantic_logger_setup.md` — multi-file logger wiring
- `references/launch_gate.md` — Flipper-based launch gating
- `references/dockerfile_patches.md` — DATABASE_URL dummy + dartsass + stderr capture
- `references/github_secrets.md` — full secret list + ci.yml notes
- `references/betterstack_otel.md` — optional OpenTelemetry traces from Rails app + CF AI Gateway
- `references/production_rb_snippets.rb` — production.rb additions
- `references/deploy_yml_template.yml` — Kamal config template
- `references/storage_yml_r2.yml` — R2 storage stanza
- `references/sentry_initializer.rb` — Sentry init
- `references/semantic_logger.rb` — exception backtrace trimmer (verbatim)
- `references/cloudflare_real_ip.rb` — middleware
- `references/post-deploy.sh` — Kamal post-deploy hook
- `references/rack_attack.rb` — IP/scanner throttles, no auth throttles
