# CLAUDE.md

## Project

A port, to a modern Rails website, of the 50-year-old real-time
multiplayer computer strategy game Empire.

The world advances on a tick of roughly a few seconds, and players expect to
see it move without refreshing the page. Two consequences worth knowing before
designing anything around it:

- Action Cable runs on Solid Cable, which stores each broadcast as a row in the
  primary database and finds it by polling. That is adequate at launch and is
  the first piece this project will outgrow. Solid Cache is not a way around it
  — it lives in the same database, so reading through it costs the same network
  round trip. When broadcast latency or write volume becomes the limit, move
  Action Cable to Redis or AnyCable; see the `rails-stack` skill's scaling
  section.
- Because those pollers never stop, the Neon compute never idles down, even
  with nobody playing. Budget for a paid plan rather than treating it as a
  problem that arrives with traffic.

**The design reference is `docs/ONTOLOGY.md`**, with `CRITERIA.md`,
`RATIONALE.md` and `ARCHITECTURE_LOG.md` beside it. They describe the code as
it is now and are updated in the same change as any behavior they describe.
Cite their IDs (`D-13`, `R-42`), never section numbers. **Bugs and gaps go to
GitHub issues**, not notes or TODO comments. Load the `design-docs` skill
before changing documented behavior or filing an issue.

## Project environment

- Ruby 4.0.10 via rbenv; development host is macOS on arm64
- Development Postgres: Docker container `playempire-postgres-dev`
  (`pgvector/pgvector:pg18`) on **host port 5435**, volume `playempire-pgdata`.
  Connects over TCP — there is no Unix socket at `/tmp`. If the container is
  gone entirely, this is the line that made it (the volume survives the
  container, so an existing `playempire-pgdata` is reattached with its data):

  ```bash
  docker run -d --name playempire-postgres-dev \
    -e POSTGRES_PASSWORD=postgres \
    -p 5435:5432 \
    -v playempire-pgdata:/var/lib/postgresql \
    pgvector/pgvector:pg18
  ```
- Docker provider: Rancher Desktop
- Image variants through libvips (`ruby-vips`)
- Full-stack Rails — server-rendered views plus Hotwire, not API-only
- No devcontainer; development happens on the host
- Homepage controller: `HomepageController`
- Aesthetic: dark futurist / terminal. **When touching SCSS or building new UI,
  load `docs/STYLEGUIDE.md` first.**

Hosting sits in Europe rather than the US: the app VM is Hetzner Nuremberg
(nbg1) and the database is Neon Frankfurt (`aws-eu-central-1`), about 300km
apart, so the app-to-database hop stays around 5-8ms. Hetzner's inexpensive CX
and CAX lines are EU-only, and the nearest US equivalent costs roughly three
times as much for half the memory. The trade is about 90-110ms per click for a
US player, which a world advancing every few seconds absorbs. Two rules follow:
keep both halves in the Frankfurt/Nuremberg pairing (pairing either with
Helsinki puts ~1,500km between them), and prefer CX (x86) over CAX (ARM),
because the Dockerfile and CI both assume amd64.

## Quick Commands

```bash
bin/dev                                              # Start dev server (Puma, Sass, jobs, game-containers service, gateway)
bundle exec rake rspec:claude                        # Run all specs (use this, not bare rspec — logs output, captures seed, skips coverage)
bundle exec rake rspec:claude ARGS="spec/path.rb"    # Run one file
bundle exec rake rspec:claude ARGS="--seed 1234"     # Replay a specific seed
bin/rubocop                                          # Lint
bin/rubocop -a                                       # Lint with autocorrect
bin/brakeman                                         # Security scan
bin/ci                                               # Run the CI steps locally (config/ci.rb) — skips system specs
```

For the full testing workflow (ordering-dependent failure methodology, factories, RSpec gotchas), load the `rails-testing` skill. For Turbo/Capybara/system-spec patterns, also load `rails-turbo`.

## Capturing learnings: prefer skills, recognize upstream-worthy knowledge

When you discover a gotcha, fix, or non-obvious pattern worth remembering, the first instinct is **update a skill file**, not write a memory. Skills live in git, persist across sessions, and travel with the project. Memories are personal to one Claude install.

Then ask: is this knowledge project-specific, or would any Rails 8 project forked from `rails-base` benefit?

- **Project-specific** (this app's domain models, business logic, one-off ops choices) → update the relevant skill in this repo and commit.
- **Generic / stack-level** (Rails 8 behavior, gem interactions, Postgres, Kamal, Cloudflare, the testing harness, anything in the default rails-base stack) → the skill update belongs upstream in `rails-base`, not here. Do NOT edit `rails-base` directly — the user controls when and how upstream changes land. Instead, write a notes file to `working/rails-base-<topic>.md` describing exactly which skill file to change, what to add or remove, and why. Mention the file's existence to the user at the next pause point so they can hand it to a `rails-base` Claude session.

`working/` is gitignored. The notes file is a handoff, not a permanent artifact — be specific enough that the upstream Claude can act on it without re-doing the diagnosis.

## Philosophy

Boring stack. YAGNI. Mostly use Rails defaults. Minimize dependencies including gems. Server-side rendering with Hotwire over SPA complexity. Postgres for everything at launch — one datastore to run, back up, and pay for — with Redis or anything else added only when a specific limit is hit, not preemptively. Normalize first, denormalize only when profiling proves it necessary. Build a hobby-sized project quickly on free/cheap-tier services first, and assume we can scale it later if it gets popular.

Never cat a file to find something in it. grep for the pattern, then read the surrounding lines with offset/limit.

## Language

Applies to what Claude writes to the user **and** to durable text in the repo — skills, docs, code comments. The reader was **not** in the work and does not share the vocabulary built up doing it. This is a hard default:

- Meaning before name. Say what a thing does in plain words first; the technical term, metric, or filename goes in parentheses if at all. "A spec that drives a real browser, so the JavaScript actually runs (`spec/system/`)" — **NOT** "the Cuprite suite".
- Plainify text. A term made up or coined while working on a task ("golden," "straggler sweep," "rigor gate," "loopback verification," "the Phase 3 spike") gets rephrased as plain English. Explain things to the user as if they have little knowledge of the docs and skills. Industry jargon — Rails, Postgres, HTTP terminology — is acceptable; jargon invented for Claude task management and skills is not. When you see made-up jargon in skills or plans, plainify it. The target is not only invented words — a real English word that is rare, archaic, or used metaphorically costs the reader the same stop-and-decode ("gloss" for *define*, "slide" for *drift*). The test is not "did I coin this?" but "will the reader have to stop and decode it?" Often the fix is deletion rather than substitution: "isn't seedable in any clean way" just loses "clean."
- Names that exist in the code are exempt. If a term is a class, method, column, or symbol in this repo (`FormSubmission`, `params.expect`, `rspec:claude`), keep it — it is what you would grep for. Define it at first use rather than renaming it in prose. The reverse mistake is worse: before coining a name, grep `app/` and `lib/` to see whether the thing already has one. Prose that renames an existing identifier destroys the only word you could have searched for.
- Don't name a thing after a virtue. No "honest," "clean," "healthy," "trust," "do-no-harm," "incumbent" as terms of art. Name what the thing measures or does. A loaded word smuggles in a judgment and makes the opposite case sound like a vice. Genuinely established terms of art are fine even when they sound loaded ("ground truth," "naive baseline," "trusted input" in the security sense, "health check" for the `/up` endpoint machinery). The rule is about *naming* — a quantity, a mode, a state, a heading. The same word doing ordinary work as a verb or as plain advice is fine: "validate, don't trust blindly" stays. The list above is a sample, not a closed set — "sane," "solid," "proper" fail the same way.
- No wordplay, puns, or cutesiness. A sentence whose point depends on noticing that a word is used two ways costs the reader a re-read and breaks the moment either term is renamed. Say it straight.
- Date every claim about the outside world. Prices, free-tier limits, vendor URLs, what a third-party service currently supports, what a named version of a tool does — all of it goes stale silently, and nothing in the text tells a reader whether a figure was checked yesterday or two years ago. Write the date and where to re-check: "as of 2026-08-16; the Hetzner console is authoritative." Keep the reasoning separate from the number, so the argument survives the figure moving.
- Plainifying must not change what the sentence claims. Hedges are usually load-bearing: "Turbo Drive intercepts the click unless the link opts out" is **not** "Turbo Drive handles navigation." Before simplifying a factual statement, find where it was established and check the simpler version is still true there. Check the new word also attaches to the right noun: the broadcast isn't slow, the connection it arrives over is.

## Stack

- Ruby 4.0.10 / Rails 8.1.4 / PostgreSQL 18 with pgvector / Kamal 2 to Hetzner
  Cloud (Nuremberg)
- Production database: Neon, Postgres 18, Frankfurt. The dev container runs the
  same major version, so `StrongMigrations.target_version = 18` is correct.
- SCSS through dartsass-rails (not cssbundling, not Tailwind)
- RSpec + FactoryBot for testing (explicit `FactoryBot.build` / `FactoryBot.create`,
  no shorthand)
- RuboCop with `rubocop-rails-omakase`; Brakeman for security; Bullet for N+1
  detection in dev
- Solid Queue, Solid Cache, and Solid Cable, all three backed by the primary
  Postgres database rather than separate ones. `SOLID_QUEUE_IN_PUMA=true`, so
  jobs run inside the web process rather than a second container.
- Active Storage on Cloudflare R2 in **every** environment, development
  included — there is no local-disk service configured
- Pagy for pagination (`Pagy::Method` in controllers, `Pagy::NumericHelpers` in
  helpers — NOT the old `Pagy::Backend` / `Pagy::Frontend`)

## Notable Gems

The less-common gems in the Gemfile, which Claude should not otherwise assume
are present:

- **flipper** / **flipper-active_record** / **flipper-ui** — feature flags
- **mission_control-jobs** — web UI for inspecting and retrying Solid Queue
  jobs, mounted at `/admin/jobs`. Its base controller is
  `Admin::BaseController` (set in `config/initializers/mission_control_jobs.rb`),
  so it needs a signed-in admin and answers 404 to everyone else; its own HTTP
  basic auth is turned off.
- **ahoy_matey** — analytics and visit tracking
- **pagy** — pagination
- **rails-pg-extras** — Postgres diagnostics (`rails pg_extras:diagnose`)
- **refrigerator** — freezes the app in production to catch code-loading issues
- **rotp** — TOTP-based two-factor authentication
- **rails_semantic_logger** — structured logging, forwarded to BetterStack in
  production
- **strong_migrations** — catches unsafe migrations
- **database_consistency** — audits schema against model declarations
  (uniqueness validations with no unique index, `presence` on nullable columns,
  mismatched foreign key types). Runs in CI as the `schema_consistency` job;
  configured in `.database_consistency.yml`.
- **pghero** (development only) — query and index statistics
- No AI client gem ships, deliberately. If one is ever wanted, see the
  `rails-stack` skill's `references/gem-shortlist.md` § AI and LLM clients.

## Third-Party Services

- **Sentry** — error tracking; org `mccarthy-consulting`, project `playempire`.
  `Sentry.capture_exception(e)` / `Sentry.capture_message(msg)`. Configured in
  `config/initializers/sentry.rb`, which reports only from production and, on
  sentry-ruby 7.x, declares what Sentry may collect in a `data_collection`
  block: client IP and user identity yes, query strings filtered by key,
  request bodies and cookies no. It also turns off Sentry's Rails structured
  logging, which on 7.x otherwise sends every SQL statement as a log — logs
  belong to BetterStack. Never set `send_default_pii` there: on 7.x it silently
  replaces the whole `data_collection` block. `config.filter_parameters` does
  not apply to the request body Sentry reads straight off Rack.
- **BetterStack** — log aggregation. `rails_semantic_logger` writes structured
  JSON to stdout, Vector on the VM collects the container logs and ships them.
  Production only; development logs to stdout and stays there. Logs only, no
  OpenTelemetry — the free tier is 1 GB/month and this app polls continuously
  even at zero traffic, so traces would exhaust it in days.
- **Brevo** — transactional email over plain SMTP (`smtp-relay.brevo.com:587`);
  development uses letter_opener. Mail must be sent **from an address at
  `mail.playempire.net`**, which is the domain carrying the DKIM records Brevo
  signs with; the apex has no authentication of its own and fails DMARC. The
  free tier is a hard cap of 300 emails/day, which is fine for signup and
  password-reset mail and nowhere near enough for per-tick notifications.
- **Cloudflare** — DNS, the proxy in front of the origin (SSL mode Full
  (strict)), and R2. DNSSEC is on and validating. The site lives at
  `playempire.net`. The `playempire.org` zone is kept only to redirect: a
  Cloudflare redirect rule sends its apex and `www` to `playempire.net` with
  the path, and Email Routing still forwards mail sent to its old addresses.
  Don't delete the zone or let the domain lapse.
- **Cloudflare R2** — S3-compatible storage behind Active Storage. Buckets
  `playempire-development-2` and `playempire-production-2`, both in Western
  Europe. Production files are served from `https://assets.playempire.net`.
  For uploading static assets, see the `r2-upload` skill.
- **Flipper** — feature flags: `Flipper.enable(:feature)` /
  `Flipper.enabled?(:feature, current_user)`. The launch gate is
  `:f202608_launched`; see "Launch gate" below.

## Production topology

Facts specific to this deployment. Credentials live in 1Password and in GitHub
Actions environment secrets (`.github/workflows/ci.yml` names each one);
nothing secret is in the repo.

- **VM**: Hetzner CX23 at 192.0.2.1, Ubuntu 26.04, x86_64. Ports 80 and
  443 accept Cloudflare ranges only; 22 is open to any, because GitHub Actions
  runner addresses change daily. Port 80 must stay open **to Cloudflare** —
  Let's Encrypt renewal traverses the proxy, so closing it breaks renewal about
  sixty days later.
- **Deploys**: `git push origin main` runs CI and, if green, deploys through
  Kamal. CI pushes the image to ghcr.io using the built-in `GITHUB_TOKEN`;
  no personal token is involved in a deploy.
- **ghcr.io**: no long-lived registry credential belongs on the VM. ghcr.io
  accepts only classic personal access tokens, and those grant their scopes
  across the whole account rather than one repository, so a token parked on the
  VM would hand anyone who reached it read access to every private package the
  account owns. Between deploys the host cannot pull, which is intended —
  recover a pruned image by deploying, never by putting a token back on the
  host. Deploying from a laptop needs a write-scoped token; mint one for that
  session and revoke it after.

  Two things do write `/root/.docker/config.json`, so it is normally non-empty:

  - Every deploy. Kamal runs `docker login` on each host with whatever
    `KAMAL_REGISTRY_PASSWORD` the deploying side supplied. From CI that is the
    built-in `GITHUB_TOKEN`, dead once the job ends.
  - `kamal app exec` **without** `--reuse`, which starts a new container and
    logs in on the host first. From a laptop that writes the long-lived token
    there in plaintext.

  `config/deploy.yml` defines `console`, `shell`, and `dbconsole` as aliases
  that pass `--reuse`, which runs inside the existing container and skips the
  login entirely. `kamal app logs` never logs in either. If a non-reuse `exec`
  does run from a laptop, clear it afterwards with
  `ssh root@<VM> docker logout ghcr.io`.
- **`.kamal/hooks/post-deploy`** runs after every deploy and is where anything
  host-level belongs. It ensures unattended security upgrades and patches
  Vector's config to drop kamal-proxy request noise and skip the filesystems it
  cannot read. Anything not reapplied here is lost on the next deploy.
- **`.kamal/hooks/pre-app-boot`** runs before each role boots (deploy,
  rollback, `kamal app boot`) and is where host setup that a container needs
  at start belongs. It pulls the pinned game and tools images
  (`GameContainers::Docker::PRODUCTION_IMAGE`, `PRODUCTION_TOOLS_IMAGE`), and creates the `playempire-games`
  network that game containers and the gateway share, with no route off it and
  no host address on it (D-20).
- **Only the `game-containers` role has Docker access** (`bin/game-containers`,
  D-20). Rails creates, runs and removes game containers by asking it over HTTP
  (`ContainerManager`), and nothing else mounts the Docker socket or sets
  `DOCKER_HOST`.
- **Migrations run over `DATABASE_URL_NEON_UNPOOLED`**, not the pooled URL.
  Migration advisory locks are session-scoped, and the pooler can release one on
  a different backend connection than took it.
- **R2 bucket names carry a `-2` suffix** because a bucket's region is pinned to
  its name permanently — deleting a bucket does not release the name, and
  recreating it reuses the original region. Create buckets in the dashboard with
  an explicit location, never through the Cloudflare MCP, which has no region
  parameter and would place them wherever the caller happens to be.

## Launch gate

The site is gated behind the `:f202608_launched` Flipper flag, checked in
`ApplicationController`. While the flag is off, the root path renders the
coming-soon page and every other path returns 404, except to a signed-in admin
(so they can set up games and turn the flag on) and in development, where the
gate never applies. `/up` is exempt because
`Rails::HealthController` descends from `ActionController::Base` rather than
`ApplicationController`; a spec pins that so it stays true.

## Authentication

Built via the `rails-authentication` skill: 3-stage signup (shared-secret gate
→ email verify → password set), signin, forgot/reset password, rack-attack
throttling, anti-enumeration uniformity. Load that skill for the full design
rationale before touching any of this.

Two adaptations from the skill's defaults, to match this project's existing
conventions rather than the skill's:

- **Secrets are `ENV[...]`, not Rails encrypted credentials** — `SIGNUP_SHARED_SECRET`,
  `EMAIL_HMAC_KEY`, `RECAPTCHA_SITE_KEY`, `RECAPTCHA_SECRET_KEY`, and the three
  `ACTIVE_RECORD_ENCRYPTION_*` keys (backing `EmailAddress#address`) all go
  through `.env` / `bin/secrets` / GitHub Actions `production` environment
  secrets, same as every other secret in this app. The Active Record
  encryption keys are set in `config/application.rb`, not an initializer —
  same reason `solid_queue.connects_to` lives there: `ActiveRecord::Railtie`'s
  own initializer configures `ActiveRecord::Encryption` from
  `config.active_record.encryption.*` before `config/initializers/*.rb` loads,
  so setting the keys from an initializer silently configures with `nil` keys.
- **Mail is Brevo/SMTP, not Resend** — where `ApplicationMailer` on Resend
  would rescue `Resend::Error::InvalidRequestError`, this app re-raises every
  `Net::SMTPFatalError` except one whose reply carries the RFC 3463 recipient
  code `5.1.1` / `5.1.3`, which it logs and drops. Rescuing the whole class
  would also swallow a rejected From address (`5.1.7` / `5.1.8`) and a wrong
  SMTP key (`5.7.8`), turning "no signup mail is reaching anyone" into a warn
  line nobody reads; the spec pins both a dropped recipient rejection and a
  raised sender rejection.

Deliberately out of scope (per the skill): account deletion, profile pages,
change-email, change-password-while-signed-in, a Security tab listing
sessions, 2FA, OAuth, magic links, passkeys, admin tooling. Sessions already
track `ip_address` / `user_agent` / `last_used_at` so a Security tab is a pure
addition later, no migration needed.

The homepage (`app/views/homepage/coming_soon.html.erb`) does not link to
signup/signin — its copy ("There is nothing to sign up for yet") stays
accurate until the launch gate actually opens, and every auth route 404s in
production until then anyway (see Launch gate below). Wire up the links when
the site actually launches.

## Known gaps

Real work that is deliberately unfinished, so nobody rediscovers these as bugs:

- **`SimpleCov.minimum_coverage` is 0** in `spec/rails_helper.rb`. Raise it to
  about 40 once there are a handful of models and controllers, and 80-90 when
  the app is real.
- **Branch protection is not enabled** on `main`; it needs a GitHub Team plan.
- **`strict_loading` is not enabled.** Bullet is on in development and is enough
  for now; Rails' built-in `strict_loading` is the next step and needs no gem.
  Turn it on per model or per association rather than globally.

## Rails 8 controller idioms

- **`params.expect`**, not `params.require(...).permit(...)`. Rails 8 idiom. The bracketed syntax (`params.expect(widget: [:name, :description])`) is what new controllers should use.
- **`form_with url:` needs `scope:`** to match it. With no `model:`, the form posts `name`, not `widget[name]`, and `params.expect(widget: [:name])` answers 400. Write `form_with url: widgets_path, scope: :widget`.
- **Array of hashes** in params is expressed with a double bracket: `params.expect(widgets: [[:name, :description]])` permits `params[:widgets]` as `[{name:, description:}, ...]`. Without the inner brackets, Rails treats it as a single hash.
- **Form re-render status**: `render :new, status: :unprocessable_content` (Rails 8). `:unprocessable_entity` is deprecated.
- **Successful destructive action** (delete/archive): `redirect_to ..., status: :see_other` is preferred (303). Rails 8's 302 default mostly works with Turbo, but 303 removes a class of subtle navigation bugs and is what Turbo documents.
- **Bad input** (param count out of range, malformed body, etc.): `head :bad_request and return`.
- **Empty response** for Turbo-only / API endpoints with no body: `head :no_content`.

## Transaction safety for side effects

A database transaction is not a logical transaction — anything outside Postgres (jobs, email, HTTP calls to Brevo or any other API) is not protected by a rollback.

- **Jobs and mailers are already handled.** `config/initializers/active_job.rb` sets `ActiveJob::Base.enqueue_after_transaction_commit = true`, so `perform_later` and `deliver_later` defer until the transaction commits and are dropped if it rolls back. Note this is *not* Rails' default — 8.1 defaults it to `false`, and the old `config.active_job.enqueue_after_transaction_commit` setting was removed in 8.1, so setting it there is a silent no-op.
- **Everything else** — third-party API calls, cache invalidation, webhooks — goes in `ActiveRecord.after_all_transactions_commit { ... }` (Rails 8, no gem needed). It runs the block immediately when there is no open transaction, so it is safe to call unconditionally.
- Both facts above are about **Rails 8.1** specifically. Re-check them on a major upgrade: if a later Rails changes the default or brings back the removed setting, this section goes wrong silently, and the symptom is jobs running for transactions that rolled back. `grep -n enqueue_after_transaction_commit config/initializers/active_job.rb` shows what the app actually sets.
- Prefer both of the above over `after_commit` model callbacks when the side effect belongs to a use case rather than to the record's lifecycle.

## Agent teams

If experimental agent teams are enabled in this session (the environment variable `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`, usually set in `~/.claude/settings.json` under `env`), proactively suggest spinning one up when work is genuinely parallelizable across model/controller/view/spec layers. Don't wait to be asked. For the role split, skill loading per role, dispatch lifecycle, and behavioral patterns to watch for, load the `agent-team` skill before spawning.

## Git Commits

Only commit when explicitly asked. When a chunk of work is done and the user moves on to something else, stop and ask before making further commits. Don't `git push` or trigger deploys — the user does that.

## Deploying

Deploys happen via GitHub Actions on push to `main`. For the full deploy + post-deploy verification workflow (Sentry, BetterStack, smoke tests, rollback, Kamal admin commands like `kamal app logs` / `kamal app exec`), see the `deploy-and-verify` skill.

## Secrets — never let a value reach the transcript

A secret printed to a terminal is in the session transcript permanently, and the only remedy afterwards is rotating it. Two enforcement layers ship in this repo:

- **A command guard, in two copies — one per editor.** Both refuse any Bash command that names `.env`, `.kamal/secrets`, `config/master.key`, or `config/credentials/*.key` in a way that could print it. They match the command's text, so they catch accidents, not someone set on getting past them: `cat .e""nv`, a shell glob like `cat .e*`, or copying the file and reading the copy all go through.

  | Editor | Guard | Path denials | Test suite |
  |---|---|---|---|
  | Claude Code | `.claude/hooks/deny-secret-reads.py` (a `PreToolUse` hook) | `.claude/settings.json` denies the Read tool on those paths | `.claude/hooks/test_deny_secret_reads.py` |
  | opencode | `.opencode/plugins/deny-secret-reads.ts` (a plugin hooked before each tool runs; it exports both the opencode 1.x and 2.x plugin shapes) | `.opencode/opencode.json` denies read and edit on the same paths; the plugin also blocks a grep tool call aimed at them | `bun .opencode/test/deny-secret-reads.ts` |

  **Keep the two in sync.** They are hand-ported to each other and share no source, so a change to the path pattern, the safe-verb list, the segment splitting, or the heredoc handling has to land in both, with the matching case added to both suites. Let them drift and the guard's behavior depends on which editor is open, with nothing announcing the difference. Run both suites after editing either — the allow cases matter as much as the block cases, since a guard that blocks ordinary setup work gets switched off and then protects nothing.

  Two behaviors worth knowing, both shared by the copies. Each `;`-separated segment is judged on its own, so an `echo` label that spells one of those paths blocks the whole line even when the command it labels is allowed — run `bin/secrets` without a label in front. And the committed `.kamal/secrets-common` is exempt, because every line in it is `NAME=$NAME` and it holds nothing to disclose. In `opencode.json` that exemption is what the two narrow globs `*.kamal/secrets` and `*.kamal/secrets.*` are for; a single `*.kamal/secrets*` would block the committed file and break ordinary setup work.

  One check exists only in the opencode copy. opencode's `grep` permission matches the search regex rather than a path, and a grep with an `include` glob searches gitignored files too (even `include: "*"` reaches `.env`), so the plugin rejects a grep whose `path` or `include` reaches a secret file (checked against opencode 1.18.32 and its ripgrep flags on 2026-10-04). Claude Code needs no equivalent, because it applies the Read denials in `.claude/settings.json` to its own Grep tool.

  An opencode plugin that fails to load produces only a `WARN` line in opencode's log, and the guard is then simply absent. After changing the plugin or upgrading opencode, run `opencode reload` and check the log (`opencode debug paths` shows where it is) for `failed to load plugin` next to `deny-secret-reads.ts`. Checked on opencode 2.0.30, 2026-10-27, where the log is `~/.local/share/opencode/log/opencode.log`.
- `bin/secrets` is the safe outlet:

  ```bash
  bin/secrets names [FILE]            # which names are set
  bin/secrets check NAME [FILE]       # absent / empty / set (N chars) — never the value
  bin/secrets lint [FILE]             # empty values, duplicates, malformed lines, CRLF
  bin/secrets diff FILE1 FILE2        # which names each file defines
  bin/secrets same NAME FILE1 FILE2   # whether two files agree on a value
  bin/secrets set NAME=VALUE [FILE]   # add or replace one line
  bin/secrets perms [FILE...]         # owner-only (600); lint flags anything looser
  ```

  FILE defaults to `.env`; pass `.kamal/secrets` for the Kamal file.

Check that a secret **has a value**, not just that its name exists — Kamal only requires the name, so an empty value passes every structural check and fails at runtime.

`bin/secrets set` puts the value on the command line, so it is for **public values only**: Sentry DSN, Cloudflare account ID, bucket names, region codes, endpoint hostnames. Real secrets — API keys, connection strings, private keys, the master key — are the user's to paste into the file. Ask; don't fetch. To add several public values at once, append with a heredoc (`cat >> .env <<'EOF'`), which the hook allows because the path is only a redirect target.

If a secret is ever printed — into a terminal, a transcript, a screenshot, a pasted log — treat it as disclosed and rotate it, rather than reasoning about who might have seen it. At setup time every credential is trivially regenerable, so rotation is far cheaper than it sounds.

## Production Env Vars

Production values (Rails master key, both Neon URLs, Sentry, Brevo, and R2) are
set as GitHub Actions secrets, in the repo's **`production` environment** —
not the repository-wide secrets page, which every job on every branch can read.
They're cross-checked against `.github/workflows/ci.yml`. `.env.example` lists
the names. The committed `.kamal/secrets-common` maps each one into the
container: every line is `NAME=$NAME`, which Kamal resolves from the deploy
job's environment. On the laptop the gitignored `.kamal/secrets` holds the real
values and wins over it, so `kamal console` works with nothing else set up.

The authoritative list of what the running app receives is
`config/deploy.yml` itself, under `env: clear:` and `env: secret:` — that
file is in the repo and stays current, so read it rather than any prose
list. To add one, see the `deploy-and-verify` skill's
`references/secrets-in-production.md`, which covers all five places a new var has to be wired
through. For why the environment tier rather than the repository tier, and
how CI avoids holding the production master key at all, see the
`rails-stack` skill's `references/configuration.md` § Secrets.

Environment variables are not the whole story here, because the app encrypts
data itself: `EmailAddress#address` uses Active Record encryption, whose three
keys are read at boot in **every** environment, so the CI spec jobs need values
too (they set throwaway ones inline — see `.github/workflows/ci.yml`). The
`rails-secrets` skill maps where each credential lives and who can read it.

`DATABASE_URL_NEON_UNPOOLED` is easy to miss, because it is not in the
rails-base default list. `KAMAL_REGISTRY_PASSWORD` is deliberately **absent**
from CI — the workflow pushes with the built-in `GITHUB_TOKEN`.

When adding a secret, check that it **has a value**, not just that the name
exists. Kamal only requires the name to be present, so an empty value passes
every structural check and then fails silently at runtime. Check without
printing it — compare its length, or test `[ -n "$VAR" ]`. Never `cat`, `grep`,
or otherwise echo `.kamal/secrets`, `.env`, or `config/master.key`; a value
printed into a terminal is a value in scrollback, in a transcript, and
plausibly in a log.

## When to Add New Gems

Before adding a gem: Is this in Rails core already? Can I write 50 lines instead? Is it actively maintained, minimal in dependencies, and widely downloaded?

Red flags: no updates in a year, many unanswered issues, under 10K downloads/day, incompatible with Rails 8, or requires architecture changes.

Good candidates: complex domains (payments, image processing), well-maintained, popular, minimal deps.

When the answer is "yes, we need one," load the `rails-stack` skill — `references/gem-shortlist.md` lists vetted candidates by problem, starting with the cases Rails 8 already handles without a gem.

## Two editors: Claude Code and opencode

This repo is set up to be opened in either, and most configuration is shared
rather than duplicated. Checked against opencode 1.18.32 on 2026-10-04, and the
skills again on 2.0.30 on 2026-10-27. `opencode debug config` shows the config
files it read, and `opencode api skill.list --param "location[directory]=$PWD"`
the skills it found (in 1.x the second was `opencode debug skill`). They are the
way to re-check after an opencode upgrade — what it reads out of `.claude/` is
its choice, not something this repo controls.

**Shared. Do not write a second copy.**

- **This file.** opencode loads `AGENTS.md`, then `CLAUDE.md`, then
  `CONTEXT.md`, so there is no `AGENTS.md` here and there should not be. The
  `OPENCODE_DISABLE_CLAUDE_CODE` environment variable turns that off; leave it
  unset.
- **`.claude/skills/**/SKILL.md`.** opencode scans `.claude/skills` as well as
  its own `.opencode/skills`, so every skill in the table below works in both.

**Per-editor, and has to be kept in step by hand.**

| | Claude Code | opencode |
|---|---|---|
| Secret command guard | `.claude/hooks/deny-secret-reads.py` | `.opencode/plugins/deny-secret-reads.ts` |
| Secret path denials | `.claude/settings.json` | `.opencode/opencode.json` |
| MCP servers | `.mcp.json` | `mcp` block in `.opencode/opencode.json` |

The guard is the one that matters — see § Secrets above for the two copies and
the rule about changing them together. opencode reads neither
`.claude/settings.json` nor `.mcp.json`, so a server added to `.mcp.json` is
invisible there until it is also written into `.opencode/opencode.json` (the
shape differs: `mcpServers` with `"type": "http"` becomes `mcp` with
`"type": "remote"`).

**The two editors ask before running commands differently, on purpose.**
`.opencode/opencode.json` has `"bash": {"*": "allow"}`, so opencode runs any
command without asking; `.claude/settings.json` carries only Read denials and
no Bash allowlist, so Claude Code asks. That setting governs destructive
commands, not secret disclosure: the opencode guard runs from a
before-execution hook (`tool.execute.before` in opencode 1.x, `execute.before`
on the tool domain in 2.x), which fires ahead of the tool body whatever the
permission says, so the allow-all does not weaken the secret protection.

**Ruby language support in opencode depends on the `lsp` block in
`.opencode/opencode.json`** — see the `rails-stack` skill's
`references/configuration.md` § "opencode's Ruby language server" before
changing it.

## Gotchas — where to look

Each cluster of gotchas has a home in a skill (which loads on demand
when the relevant work is happening), rather than living here.

| When you're doing... | Load |
|---|---|
| Catching up this project to changes in rails-base | `rails-base-catchup` skill |
| Anything in `config/`, the Dockerfile, or Kamal/deploy infra | `rails-stack` skill § `configuration.md` |
| Adding, choosing, or configuring a gem; local dev broken (Postgres, dartsass, `bin/dev`) | `rails-stack` skill |
| Writing or fixing a migration | `strong-migrations-pg18` skill |
| Anything Turbo / Hotwire / Stimulus / system specs | `rails-turbo` skill |
| Running or debugging specs | `rails-testing` skill |
| Anything Cloudflare AI Gateway / Anthropic / pgvector / RAG | `ai-features` skill |
| Keying a hash, grouping rows, reconciling data from another system, or a script that writes a file other code reads | `ruby-lookups-and-grouping` skill |
| Copying production tables into the development database | `rails-stack` skill § `production-data-in-development.md` |
| R2 uploads | `r2-upload` skill |
| Anything in `gateway/`, an Empire command, the line protocol, or empserver C source | `empire-server` skill |
| Writing or fixing a spec for code that calls `EmpireGateway` (record real replies, don't write them by hand) | `empire-server` skill § `testing-with-recorded-replies.md` |
| How the game is played — commands, sectors, updates, what a new player needs to know; what the play screen's panes, map buttons and sector box mean | `how-to-play-empire` skill |
| Designing or building the bot that plays Empire | `empire-bot-design` skill |
| Auth (signup / signin / password reset / rack-attack) | `rails-authentication` skill |
| Handling any credential, token, or connection string; deciding where a secret belongs; auditing what CI or a pull request can read | `rails-secrets` skill (and § Secrets above for `bin/secrets`) |
| Deploys / Sentry / BetterStack post-deploy verification; reading production logs to follow a player's actions; moving the live app to a new domain | `deploy-and-verify` skill |
| Building HTML in a helper or view — anything that tempts you toward `html_safe` or `raw` | `rails-html-safety` skill |
| Looking at the running dev app, signed in as a real user: screenshots, checking a UI change against real dev data | `view-dev-app` skill |
| Changing behavior the design docs describe; an ID like `D-13` or `R-42` in a comment or spec; asking why something is built this way; filing or closing a GitHub issue | `design-docs` skill |

`agent-team` is deliberately absent from the table because § Agent teams above
routes to it.

**Keeping the table current is a manual job.** `ls .claude/skills/` is what this
project has; the table is a hand-written index of it, and nothing reconciles the
two. Add a row when you add a skill and drop one when you delete a skill — a
skill missing from here is a skill that mostly does not get loaded, since this
table is the main dispatcher.

The few items that don't fit any of the above:

- Dev DB connects via TCP (`host: localhost`), not Unix socket — Docker Postgres has no socket at `/tmp`.
- `.env` file required: `cp .env.example .env` (gitignored; see `.env.example` for vars).
- `.mcp.json` is project-scoped and gitignored. Copy `.mcp.json.example` if MCP servers aren't configured.
- Never edit a file in place with `ruby -i` (or `ruby -pi`, `-0pi`, and so on). Ruby empties the file before the script runs, so if the script raises, the file is left empty or cut short, and only a git commit or a backup can bring the contents back. Use the Edit tool. For a scripted edit, read the file, build the new text, check it, and only then write it back (`File.write`, or Python's `open(f, "w")`). Checked 2026-10-04 on Ruby 4.0.5: `perl -i` and macOS `sed -i ''` left the original intact when the script failed.
- Every CI gate runs in `RAILS_ENV=test`. A check that passes only in development has found a difference worth chasing, not a configuration worth adopting — see the `rails-testing` skill § "Every gate runs in `RAILS_ENV=test`".
- The app trusts `CF-Connecting-IP` on any connection from a Cloudflare address (`app/middleware/cloudflare_real_ip.rb`). That check can't tell this site's traffic from anything else leaving Cloudflare's network, so it is only safe while the Hetzner firewall keeps ports 80 and 443 closed to everything but Cloudflare. `dotenv bin/check-origin-firewall` checks that, exiting 1 if the origin is directly reachable and 2 if it could not tell — 2 is not a pass. Run it after touching DNS, the firewall, or Cloudflare's proxy settings; the failure is invisible from inside the app, because every rate limit keyed on `request.remote_ip` simply stops protecting anything.
- `bin/check-game-containers` checks, over SSH, that every running game container on the production host is locked down (D-20): unprivileged, no shell, and able to reach only the gateway and other games. It exits 1 on a failed check and 2 when it couldn't check, which includes there being no running game. Run it after changing `ContainerManager`, the game image, the network, or the hook that sets them up.

### Supervising a backgrounded `rails runner` job

`bin/rails runner path/to/script.rb` replaces its own command line with the **absolute path of the script and nothing else** — the words `ruby`, `bin/rails` and `runner` are gone. So checks like `pgrep -f ruby` report a running job as absent.

Capture the PID at launch and ask the kernel instead:

```bash
bin/rails runner foo.rb > foo.log 2>&1 &
echo $! > foo.pid

kill -0 "$(cat foo.pid)" && echo alive   # exit 0 means the process exists
ls -l foo.log                            # or: is the output still growing?
```

If all you have is a name, `pgrep -f <script-basename>` should match — but a zero result there means "didn't find it," not "it's gone."

### Database reset

```bash
rails db:reset                                    # development: drop + create + migrate + seed
rails db:reset RAILS_ENV=test                     # test
rails db:drop db:create db:migrate RAILS_ENV=test # skip seeds
```

If `db:drop` fails with "database is being accessed by other users," stop the dev
server first. `bin/dev` execs its real command, so its own name never appears in a
live process and `pkill -f "bin/dev"` matches nothing. Find it by port and signal the
whole process group, which catches the css watcher and Solid Queue worker too:

```bash
PGID=$(ps -o pgid= -p "$(lsof -ti :3000 -sTCP:LISTEN)" | tr -d ' ')
kill -TERM -"$PGID"
```

See the `rails-stack` skill's `references/local-dev-troubleshooting.md` § "Dev server
won't die" for the fallback when nothing holds the port, and for orphaned processes,
which no longer belong to a group you can reach this way.
