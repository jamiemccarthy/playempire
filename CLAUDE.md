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

## Keep GPL material separate from this app

Empire is under the GPL. No license is granted for Play Empire (`LICENSE`). Keeping
the two strictly separate is important, and D-2 in `docs/RATIONALE.md` is the
full account: what came from Empire, where it is, and why.

- **Don't copy, translate or closely adapt Empire's source** (C code, headers,
  cost tables, formulas, text) into this repository, in any language. Reading
  it to learn how the server behaves is fine; then write our own code for what
  the site needs.
- **Ask the running server instead** of working out its answer here, through
  the gateway. Where the app needs data from Empire's source, generate it at
  build time into a file git ignores, as `empire_files:generate` does.
- **Be strictest with JavaScript.** Pages and scripts sent to browsers are
  copies handed out, which is when the GPL's terms apply, and one adapted
  script could be argued to reach every script that imports it.
- **If something seems to need Empire's material, stop and ask Jamie.** The
  few exceptions are listed in D-2. A new one is added there, carries Empire's
  copyright and license notice, and is named on the credits page if browsers
  receive it.

Changes to Empire itself go in the public empserver-docker repository, which is
under the GPL.

## Project environment

- Ruby 4.0.10 via rbenv; development host is macOS on arm64
- Development Postgres: Docker container `playempire-postgres-dev`
  (`pgvector/pgvector:pg18`) on **host port 5436**, volume `playempire-pgdata`.
  Connects over TCP — there is no Unix socket at `/tmp`. If the container is
  gone entirely, this is the line that made it (the volume survives the
  container, so an existing `playempire-pgdata` is reattached with its data):

  ```bash
  docker run -d --name playempire-postgres-dev \
    -e POSTGRES_PASSWORD=postgres \
    -p 127.0.0.1:5436:5432 \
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
bin/check-skills                                     # Check skills and CLAUDE.md: broken pointers, layout, claims about the code
bin/brakeman                                         # Security scan
bin/ci                                               # Run the CI steps locally (config/ci.rb) — skips system specs
```

For the full testing workflow (ordering-dependent failure methodology, factories, RSpec gotchas), load the `rails-testing` skill. For Turbo/Capybara/system-spec patterns, also load `rails-turbo`.

## Capturing learnings: prefer skills, recognize upstream-worthy knowledge

When you discover a gotcha, fix, or non-obvious pattern worth remembering, the first instinct is **update a skill file**, not write a memory. Skills live in git, persist across sessions, and travel with the project. Memories are personal to one Claude install.

Then ask: is this knowledge project-specific, or would any project built from the forty-dollar-rails template benefit? (This project was made from it; `rails-base` in older commits is its former name.)

- **Project-specific** (this app's domain models, business logic, one-off ops choices) → update the relevant skill in this repo and commit.
- **Generic / stack-level** (Rails 8 behavior, gem interactions, Postgres, Kamal, Cloudflare, the testing harness, anything in the template's default stack) → fix it here if it is hurting this project, then offer to report it upstream as a GitHub issue on `jamiemccarthy/forty-dollar-rails`. Raise it at the next pause point rather than interrupting. Write the issue as public, whatever that repository's visibility is now; the `forty-dollar-upgrade` skill § "Report what belongs upstream as an issue" has the steps: draft it, strip everything that belongs to this project, and file it only once the user approves the exact text.

To find what is worth documenting, count the tool calls that failed in past sessions. How to do that, and how to keep what each session loads small, is in the `rails-stack` skill's `references/claude-sessions.md`; read it before writing or splitting a skill.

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
  Europe. Production files are served from `https://assets.playempire.net`,
  which makes the whole production bucket public. A Cloudflare rule blocks every
  folder there but `/sector-animations/`. Before serving files from another
  folder, or uploading static assets, see the `r2-upload` skill. Game backups
  go to private buckets, set as `BACKUP_BUCKET`:
  `playempire-development-backups` and `playempire-production-backups` (D-38).
  Never give those a custom domain or an `r2.dev` address.
- **Flipper** — feature flags: `Flipper.enable(:feature)` /
  `Flipper.enabled?(:feature, current_user)`. The launch gate is
  `:f202608_launched`; see "Launch gate" below.

## Production topology

Facts specific to this deployment. Credentials live in 1Password and in GitHub
Actions environment secrets (`.github/workflows/ci.yml` names each one);
nothing secret is in the repo.

- **VM**: Hetzner CX23, Ubuntu 26.04, x86_64. Its address is kept out of the
  repo: `.kamal/host` (gitignored) holds it on the laptop, and the
  `DEPLOY_HOST` secret in CI. Connect with
  `ssh root@"$(cat .kamal/host)"`. Ports 80 and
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
  Vector's config to drop kamal-proxy request noise, withhold the passwords
  Empire servers log, and skip the filesystems it cannot read. Anything not reapplied here is lost on the next deploy.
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
gate never applies. The gate is open in production (as of 2026-12-23; to
check, see whether the live homepage links to signup). `/up` is exempt because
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
- **Mail is Brevo over SMTP** — `ApplicationMailer` re-raises every
  `Net::SMTPFatalError` except one whose reply carries the RFC 3463 recipient
  code `5.1.1` / `5.1.3`, which it logs and drops. Rescuing the whole class
  would also swallow a rejected From address (`5.1.7` / `5.1.8`), turning "no
  signup mail is reaching anyone" into a warn line nobody reads. A wrong SMTP
  key (`535`) raises `Net::SMTPAuthenticationError`, a different class that is
  never rescued. The log line names the recipient by HMAC, never by address.

Deliberately out of scope (per the skill): account deletion, profile pages,
change-email, change-password-while-signed-in, a Security tab listing
sessions, 2FA, OAuth, magic links, passkeys, admin tooling. Sessions already
track `ip_address` / `user_agent` / `last_used_at` so a Security tab is a pure
addition later, no migration needed.

The homepage (`app/views/homepage/coming_soon.html.erb`) links to signup and
signin only while the launch gate is open (`launched?`). With the gate closed it
says "There is nothing to sign up for yet", and every auth route answers 404 in
production (see Launch gate above).

## Known gaps

Real work that is deliberately unfinished, so nobody rediscovers these as bugs:

- **`SimpleCov.minimum_coverage` is 0** in `spec/rails_helper.rb`. Raise it to
  about 40 once there are a handful of models and controllers, and 80-90 when
  the app is real.
- **CI isn't required before a push to `main`.** The "Protect main" ruleset only
  refuses force-pushes and deleting the branch, because Jamie pushes to `main`
  directly. A failing CI run still stops the deploy.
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

Only commit when explicitly asked, with one exception: commit a security update to `main` without asking, by itself, as § "Security updates" describes. When a chunk of work is done and the user moves on to something else, stop and ask before making further commits. Don't `git push` or trigger deploys — the user does that.

## Security updates

On the first message of a session, before starting on the request, see whether the last check for security notices was in the past 24 hours:

```bash
find tmp -maxdepth 1 -name last-security-check -mmin -1440   # prints the file's path if it was
```

If it prints nothing, read the `rails-stack` skill's `references/security-updates.md` and make the check. It also covers fixing what the check finds. Read it before fixing any vulnerable gem, however you heard about it. These rules always apply:

- **One commit for the fix and nothing else.** Upgrade with `bundle update <gem> --conservative`.
- **Pause and ask the user how to proceed** if `Gemfile` or `Gemfile.lock` has uncommitted changes, or if the current branch isn't `main` and might not switch cleanly to `main` and back.
- **After a fix, stop.** Tell the user what was fixed, advise them to push it, and remind them what they originally asked for. Continue when they reply.
- **Never change the Ruby version without asking**, not even for a point release.

Skip the check in a subagent.

## Deploying

Deploys happen via GitHub Actions on push to `main`. For the full deploy + post-deploy verification workflow (Sentry, BetterStack, smoke tests, rollback, Kamal admin commands like `kamal app logs` / `kamal app exec`), see the `deploy-and-verify` skill.

## Secrets — never let a value reach the transcript

A secret printed to a terminal is in the session transcript permanently, and the only remedy afterwards is rotating it. Two enforcement layers ship in this repo:

- **A command guard** refuses shell commands and file reads that could print `.env`, `.kamal/secrets`, `config/master.key`, or `config/credentials/*.key`. It judges the command's text, so it also refuses harmless commands that only mention one of those paths, in an `echo` label or a search pattern for example. Drop the mention; don't disguise it. The committed `.kamal/secrets-common` is exempt, because it holds no values. **Before changing the guard**, read the `rails-secrets` skill's `references/command-guard.md`: there are two hand-written copies, one per editor, that have to change together.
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

`config/deploy.yml`, under `env: clear:` and `env: secret:`, is the authoritative
list of what the running app receives.

- **To add one**, see the `deploy-and-verify` skill's
  `references/secrets-in-production.md`. It has to be wired through five places,
  and missing one leaves it empty in production.
- **`DATABASE_URL_NEON_UNPOOLED`** is easy to miss, because the template doesn't
  have it. `KAMAL_REGISTRY_PASSWORD` is deliberately **absent** from CI: the
  workflow pushes with the built-in `GITHUB_TOKEN`.
- **The Active Record encryption keys are read at boot in every environment**, so
  CI's spec jobs set throwaway values inline, never production's. The
  `rails-secrets` skill maps where each credential lives and who can read it.

## When to Add New Gems

Before adding a gem: Is this in Rails core already? Can I write 50 lines instead? Is it actively maintained, minimal in dependencies, and widely downloaded?

Red flags: no updates in a year, many unanswered issues, under 10K downloads/day, incompatible with Rails 8, or requires architecture changes.

Good candidates: complex domains (payments, image processing), well-maintained, popular, minimal deps.

When the answer is "yes, we need one," load the `rails-stack` skill — `references/gem-shortlist.md` lists vetted candidates by problem, starting with the cases Rails 8 already handles without a gem.

## Two editors: Claude Code and opencode

This repo can be opened in either. Most configuration is shared; some has to be
kept in step by hand.

- **Shared — do not write a second copy.** opencode reads this file (so there
  is no `AGENTS.md`, and there should not be) and the skills under
  `.claude/skills/`.
- **Per-editor, kept in step by hand:** the secret command guard and its path
  denials (§ Secrets), and MCP servers. Claude Code's are in `.mcp.json`.
  opencode has none set up, and needs an `mcp` block in
  `.opencode/opencode.json` to get any.
- **Both editors ask before running a shell command.** Keep it that way in
  both: no Bash allowlist in `.claude/settings.json`, and `"bash": {"*":
  "ask"}` in `.opencode/opencode.json`, written out rather than left to
  opencode's default.

Before changing any of this, or after an opencode upgrade, read the
`rails-stack` skill's `references/configuration.md` § Two editors (and
§ "opencode's Ruby language server" before touching the `lsp` block).

## Gotchas — where to look

Each cluster of gotchas has a home in a skill (which loads on demand
when the relevant work is happening), rather than living here.

| When you're doing... | Load |
|---|---|
| Pulling in changes from the forty-dollar-rails template, or reporting a learning upstream | `forty-dollar-upgrade` skill |
| Anything in `config/`, the Dockerfile, or Kamal/deploy infra | `rails-stack` skill § `configuration.md` |
| Adding, choosing, or configuring a gem; local dev broken (Postgres, dartsass, `bin/dev`) | `rails-stack` skill |
| A security notice: a vulnerable gem or Ruby version, a failed Dependency Audit, a Dependabot alert or PR | `rails-stack` skill § `security-updates.md` |
| Upgrading Ruby | `rails-stack` skill § `configuration.md` |
| Writing or fixing a migration | `strong-migrations-pg18` skill |
| Anything Turbo / Hotwire / Stimulus / system specs | `rails-turbo` skill |
| Running or debugging specs | `rails-testing` skill |
| Anything Cloudflare AI Gateway / Anthropic / pgvector / RAG | `ai-features` skill |
| Keying a hash, grouping rows, reconciling data from another system, or a script that writes a file other code reads | `ruby-lookups-and-grouping` skill |
| A SQL query against the production database | `rails-stack` skill § `querying-production.md` |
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
- The command list, manual pages, ship types, sector types and question list come from Empire's source, so they are generated from the public empserver-docker repository and gitignored (D-2, `EmpireFiles::PATHS`); the app doesn't boot without them. `bin/setup` makes them. Run `bin/rails empire_files:generate` again after changing `GameContainers::Docker::PRODUCTION_IMAGE`.
- `.mcp.json` is project-scoped and gitignored. Copy `.mcp.json.example` if MCP servers aren't configured.
- Never edit a file in place with `ruby -i` (or `ruby -pi`, `-0pi`, and so on). Ruby empties the file before the script runs, so if the script raises, the file is left empty or cut short, and only a git commit or a backup can bring the contents back. Use the Edit tool. For a scripted edit, read the file, build the new text, check it, and only then write it back (`File.write`, or Python's `open(f, "w")`). Checked 2026-10-04 on Ruby 4.0.5: `perl -i` and macOS `sed -i ''` left the original intact when the script failed.
- CI runs its checks in `RAILS_ENV=test`, apart from the `lint` job's class-loading check (development). A check that passes only in development has found a difference worth chasing, not a configuration worth adopting — see the `rails-testing` skill § "CI runs its checks in `RAILS_ENV=test`".
- The app trusts `CF-Connecting-IP` on any connection from a Cloudflare address (`app/middleware/cloudflare_real_ip.rb`). That check can't tell this site's traffic from anything else leaving Cloudflare's network, so it is only safe while the Hetzner firewall keeps ports 80 and 443 closed to everything but Cloudflare. `dotenv bin/check-origin-firewall` checks that, exiting 1 if the origin is directly reachable and 2 if it could not tell — 2 is not a pass. Run it after touching DNS, the firewall, or Cloudflare's proxy settings; the failure is invisible from inside the app, because every rate limit keyed on `request.remote_ip` simply stops protecting anything.
- `bin/check-game-containers` checks, over SSH, that every running game container on the production host is locked down (D-20): unprivileged, no shell, and able to reach only the gateway and other games. It exits 1 on a failed check and 2 when it couldn't check, which includes there being no running game. Run it after changing `ContainerManager`, the game image, the network, or the hook that sets them up.
- `pgrep -f ruby` reports a running `bin/rails runner` job as absent, and `pkill -f "bin/dev"` matches nothing: both programs replace their own command line. Resetting a database, stopping the dev server, and checking on a backgrounded runner job are in the `rails-stack` skill's `references/local-dev-troubleshooting.md`.
