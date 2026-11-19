# Project Architecture Decision Record

## Purpose

This document records Playempire's infrastructure and tooling decisions: hosting, the database, deployment, observability, mail, feature flags, CI, and the editor setup. It is a twelve-factor, Postgres-backed Rails app with CI, automatic CD, exception capture, structured logging and feature flags.

The game's own design (what exists, the rules, and why) is in `docs/ONTOLOGY.md` and `docs/RATIONALE.md`. This document covers the platform underneath it.

## High-level goals

The app should:

- reflect the state of the art in 2026 Rails practice
- stay close to Rails defaults where that keeps things simpler
- use Kamal for deployment to a plain Ubuntu VM
- prefer cheap or free third-party services where practical
- have good local developer ergonomics

## Rails and ecosystem assumptions

The decisions assumed the following ecosystem state:

- Rails 8.1 is mature and stable
- Kamal is considered a mainstream Rails deployment path
- Ruby 4.0.10 is the current stable release
- VS Code is a commonly-preferred IDE
- Most development is assisted by Claude Code
- Rails defaults are preferred unless there is a strong reason to deviate

## What Rails defaults should be preserved

- Rails 8.1
- RSpec for testing
- Propshaft / Hotwire / Importmap style default frontend stack
- Rails 8 default authentication approach for now
- no Redis at launch
- Solid Queue in production, using the standard Rails / Kamal pattern

Deviations from Rails defaults should be limited and intentional.

## Trustworthy ongoing sources of Rails opinions and practice

The following sources were identified as trustworthy or high-signal for modern Rails tooling and opinions:

- Rails Guides
- Rails Blog
- Rails official YouTube channel
- Marco Roth - marcoroth.dev
- Aaron Patterson - tenderlove.dev
- Andre Arko - andre.arko.net
- Boring Rails - boringrails.com
- Obie Fernandez's writing on Medium
- Justin Searls - justin.searls.co

Official Rails materials, Kamal documentation, and pragmatic community writeups provide more signal on deployment than blog discourse alone.

## Hosting and deployment conclusions

### Deployment method

The deployment path follows the natural Rails 8 direction:

- Kamal
- Docker-based deploys
- plain Ubuntu VM
- auto-deploy on push to `main`

### SSL architecture

Two separate SSL certificates are involved. Cloudflare automatically manages the public-facing certificate that browsers see — this is issued by Cloudflare's own CA, not Let's Encrypt. kamal-proxy provisions a Let's Encrypt certificate on the origin VM, which encrypts the Cloudflare-to-Hetzner connection. Cloudflare's "Full (strict)" mode validates this origin cert. Both certificates are auto-renewed by the party that manages them.

### VM hosting choice

The preferred VM host is:

- **Hetzner Cloud in Nuremberg (nbg1)**

Reasoning:

- cheap, and cheaper in Europe than anywhere Hetzner offers in the US:
  Hetzner's inexpensive CX (Intel) and CAX (ARM) lines are EU-only, and the
  US locations carry AMD only. A CX23 is $6.49/mo for 2 vCPU and 4 GB; the
  cheapest Ashburn box is $20.49/mo for 2 GB. That is not a Hetzner quirk —
  DigitalOcean, Linode, and Vultr all charge around $24/mo for 4 GB in the US.
- Kamal-friendly, because it is just a normal VM provider
- a good fit for a plain Ubuntu host
- geographically close to the chosen managed Postgres region
- prefer CX (x86) over CAX (ARM): GitHub Actions runners are x86_64, and the
  Dockerfile and CI both assume amd64, so ARM would mean emulation or ARM
  runners

The cost of hosting in Europe is roughly 90-110ms per click for a US player,
which a world advancing every few seconds absorbs. Worth revisiting only if a
US-concentrated player base actually appears; moving a Kamal app between VMs is
an edit to `config/deploy.yml`, not a rebuild.

### Managed Postgres choice

The chosen default Postgres provider is:

- **Neon in AWS eu-central-1 (Frankfurt)**

Reasoning:

- pgvector compatibility matters for future work
- the region pairs with Nuremberg hosting for low latency
- managed Postgres is preferred over self-hosting because it reduces operational burden
- one Neon account covers several hobby projects

#### The free tier does not cover an always-on site

The original reasoning listed Neon's free tier as a draw for hobby
projects. That holds only for a site that is switched off part of the
time, and it is worth stating plainly because the mistake is easy to
repeat.

Neon bills **compute size × time not suspended**, not queries. The
compute suspends only after a window of complete database silence.
Solid Queue and Solid Cable poll continuously, so a running app never
produces that silence at any polling interval, and a never-suspending
compute at the smallest size costs roughly 180 CU-hours a month against
a free allowance of 100.

The practical consequences:

- **Free tier**: viable when the VM is shut down overnight and when
  idle, which is a real pattern for a project still being built.
- **Always-on**: expect a paid plan. The cost is per database rather
  than per site, so several hobby projects can share one.
- **The alternative**, if the bill matters more than the operational
  simplicity, is to move the Solid trio onto Postgres on the app's own
  VM and leave Neon holding only application data, where it can suspend
  between real visits.

The arithmetic, since polling intervals are the lever people reach for
first and it is the wrong one:

| Poller | Default | Bumped | vs. a 5-minute suspend window |
|---|---|---|---|
| Solid Cable listener | 0.1 s | *(usually left alone)* | 3000× too often |
| Solid Queue workers | 0.1 s | 2 s | 150× too often even bumped |
| Solid Queue dispatchers | 1 s | 10 s | 30× too often even bumped |

Suspension needs a window of **complete** database silence — 5 minutes on
the Free plan, where it is mandatory and not configurable, and a setting
you choose on paid plans. Any single poller above keeps the compute awake
permanently. Bumping 0.1 s to 2 s cuts query count twentyfold and idle
time not at all, so CU-hours are unchanged.

That sets a floor: a compute that never suspends costs its size × ~730
hours a month, which at the smallest size is ~180 CU-hours against the
Free plan's published allowance of 100 per project. That figure has
changed before — check it rather than trusting this line. The conclusion
does not depend on the exact number: an always-on app cannot fit the free
tier by tuning.

### Why self-hosted Postgres was rejected as the default

Postgres as a container on the same VM (for example as a Kamal accessory) was considered but rejected as the default.

Main reasons:

- backups and restore become the developer's responsibility
- upgrades and maintenance become the developer's responsibility
- durable storage and VM rebuild procedures need explicit planning
- keeping the database alive through VM failure requires more operational work
- the dollar savings are probably not worth the extra hassle for this use case

The decision was to begin on Neon's free tier during development and pay for the managed database once the site is running continuously.

## Latency requirement between app host and database

Desired target:

- ideally around 1 to 2 ms
- at least under roughly 10 ms

The chosen pairing keeps compute and database about 300km apart, which holds
the hop to roughly 5-8ms:

- Hetzner Nuremberg VM
- Neon Frankfurt database

Never pair either half with Neon Helsinki: ~1,500km puts the database 25-30ms
from the app.

## Observability and operations stack

Best-of-breed services over an all-in-one platform, as long as costs remain very low.

### Error tracking

- **Sentry** — good reputation, suitable for multiple projects, acceptable free tier

### Uptime monitoring

- **Better Stack** — the uptime monitor watches `/up`. Chosen over a separate
  service because Better Stack is already in use for log shipping, so this adds
  no new account. It does mean uptime alerting and log alerting share a
  provider; an outage at Better Stack takes out both.

### Log shipping

- **Better Stack** — free or very cheap entry point, separate from Sentry

Logging should be wired by default if it stays free or very cheap.

### Watching the parts that ordinary request logging misses

Background jobs and WebSocket connections are both invisible to normal
request monitoring — a job runs outside any request, and a WebSocket
produces one log line at the handshake and nothing for the hours
afterwards.

- **Jobs**: the `mission_control-jobs` gem, a web UI for inspecting and
  retrying Solid Queue jobs. Mounted at `/admin/jobs` behind
  `Admin::BaseController`, so only a signed-in admin can reach it.
- **Action Cable**: copy-in code, not a gem. Structured log lines for
  channel action duration, broadcast delivery lag, and connection
  count, charted and alerted on in Better Stack. It lives in the
  `rails-turbo` skill's `references/cable-monitoring.md`. Not yet wired
  up in this app.

The conventional answer for Action Cable metrics is Yabeda feeding
Prometheus feeding Grafana. Rejected as the default because it means
running two more services to get charts, on a stack whose whole premise
is one VM and one database. The measurements themselves are a
subtraction and an array length, and the logs already go somewhere that
can chart them. If the app outgrows log fields and needs real histograms
and percentiles, make the Prometheus move deliberately.

The one measurement that earns its keep is **delivery lag**, because the
failure it catches is silent: a misconfigured `polling_interval` kills
the Solid Cable listener thread, and broadcasts then go on being written
to the database normally while no subscriber ever receives one.
Connection counts and table sizes both look healthy throughout. The
alert that matters is therefore absence — no delivery line in five
minutes — not a threshold.

## Email provider choice

- **Brevo** — the app needs transactional email (signup verification,
  password resets). Brevo speaks plain SMTP, so Action Mailer needs no
  provider gem at all, only an `smtp_settings` block. The free tier is 300
  emails/day, a hard cap rather than a throttle.
  - The SMTP key is restricted to the production VM's IP address, so a send
    from anywhere else is rejected; development delivers to letter_opener and
    never reaches Brevo.
  - Mail must be sent from an address at `mail.playempire.net`. That subdomain
    carries the DKIM records Brevo signs with; the apex has no authentication
    of its own and would fail DMARC.
  - Supersedes an earlier choice of Resend. The `resend` gem and its
    initializer are not present.

## Feature flags

- **Flipper** — internal rollout and simple feature toggles. No need for elaborate customer targeting at this stage.

## AI-related defaults

Development uses Claude Code in the editor. The app itself has no features
backed by an LLM today; the decisions below apply when one is added.

### Client strategy: no gem until a feature needs one

**No LLM client gem ships.** One is chosen on the day a feature needs it.

This layer is still moving: client gems that looked safe a year ago went
dormant while the official provider SDKs and a credible multi-provider gem
arrived and now release constantly. A gem chosen against a real requirement
will be better-chosen than one picked in advance.

Candidates, with the trade-off, live in the `rails-stack` skill's
`references/gem-shortlist.md` § "AI and LLM clients". The short version:
`ruby_llm` for one interface over several providers, `anthropic` or `openai`
for a settled single provider.

Consequences:

- Nothing in `app/`, `config/`, or the Gemfile assumes a provider.
- Whatever client is added goes behind a thin app-level wrapper, so the
  gateway configuration is a one-file concern and the choice stays
  reversible.
- `neighbor` (pgvector similarity search) and a tokenizer are likewise not
  installed. Add them with the feature that needs them; note that
  `tiktoken_ruby` is OpenAI's tokenizer and is wrong for Claude.

### AI network path: gateway by default, key placement open

LLM calls go through **Cloudflare AI Gateway**, for centralized logging,
caching, cost visibility, and rate limiting, whichever client and provider is
picked.

**Where the provider key lives is decided when the first feature is built.**
Both options:

| | Direct key | BYOK (bring your own keys) |
|---|---|---|
| Provider key is held by | the app, in its secrets | Cloudflare |
| App env vars | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_GATEWAY_ID`, `ANTHROPIC_API_KEY` / `OPENAI_API_KEY` | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_GATEWAY_ID`, `CF_AIG_TOKEN`, `CF_AIG_BYOK_ALIAS` |
| Setup cost | low — one key, works immediately | higher — store the key in CF, alias it, create a gateway auth token |
| Key rotation | redeploy the app | in the Cloudflare dashboard, no deploy |
| If the gateway URL leaks | the caller still needs your key | an unauthenticated gateway spends your money; authenticate it |

BYOK is the stronger position: the app never holds a provider key at all, so a
leaked `.kamal/secrets` or a compromised container doesn't expose one, and
rotation doesn't involve a deploy. It costs more setup and has a specific
failure mode — Cloudflare substitutes the stored key **only when the incoming
request carries no auth header of its own**, and most client gems send one by
default, which silently defeats BYOK and surfaces as what looks like a bad-key
error.

Direct-key is a legitimate starting point, and moving to BYOK later is a
contained change: the client wrapper and the env vars, not the call sites.

Neither set of environment variables is in `.env.example` or
`config/deploy.yml` yet; add the chosen set with the feature. Setup and
troubleshooting for both are in the `ai-features` skill.

## IDE and editor assumptions

- **VS Code** with recommended extensions for Ruby LSP, Claude Code, and Rails workflow
- No GitHub Copilot

## Linting and formatting

- **RuboCop Rails Omakase** — DHH's opinionated style guide
- StandardRB was discussed but not selected

## Secrets and credentials workflow

The workflow is layered:

- 1Password is the long-term place to remember secrets and tokens
- local development uses `.env` / dotenv and normal Rails secret handling
- GitHub Secrets hold deployment-time secrets such as `RAILS_MASTER_KEY` and registry credentials
- secrets are copied from 1Password into GitHub's web UI as needed

These are not mutually exclusive systems. They serve different roles.

## CI and CD decisions

### Merge and deploy model

- auto-deploy on push to `main`
- deployment is done through Kamal

### Branch and PR CI requirements

GitHub CI runs on branches and pull requests and includes:

- test suite
- RuboCop / omakase linting
- Brakeman

Policy: Brakeman failures should block merging to `main`. This requires configuring GitHub branch protection rules to require the `scan_ruby` status check to pass. The CI workflow enforces this by making `deploy` depend on `scan_ruby`, but the merge gate itself is a repo setting.

### Dependency audit policy

Dependency audit does **not** run on every branch / PR. Instead, it runs on a cron schedule early in the morning UTC, twice a week (Tuesday and Saturday; `.github/workflows/audit.yml` is authoritative).

### Local developer hooks

No local git hooks. Linting and security scanning run in CI only.

## Deployment configuration expectations

The Kamal configuration should assume:

- Ubuntu on Hetzner Cloud in Nuremberg (nbg1)
- managed Postgres provided by Neon
- container registry credentials available as secrets
- `DATABASE_URL` provided by Neon
- `RAILS_MASTER_KEY` provided through secrets
- environment variables for Sentry, Better Stack, Brevo, and Cloudflare R2
- production use of Solid Queue in the Rails-supported pattern

## GitHub Actions expectations

Two workflows:

### 1. CI workflow

Runs on pushes and pull requests. Includes:

- Ruby setup
- service database for tests
- bundle install with caching
- database preparation
- test suite
- RuboCop
- Brakeman
- deploy job (on push to `main` only, gated on all other jobs passing)

### 2. Dependency audit workflow

Runs on a schedule (see § Dependency audit policy) and on manual trigger. Includes:

- Bundler Audit (Ruby gems)
- Importmap Audit (JavaScript dependencies)

## Final chosen defaults

- **Rails version:** 8.1.x
- **Ruby version:** 4.0.10
- **Test framework:** RSpec
- **Frontend approach:** Rails defaults (Propshaft / Hotwire / Importmap)
- **CSS:** Dart Sass via dartsass-rails
- **Authentication:** Rails 8 built-in auth approach
- **Deployment:** Kamal
- **VM host:** Hetzner Cloud, Nuremberg (nbg1)
- **Database:** Neon, aws-eu-central-1 (Frankfurt), pgvector-capable. A paid tier is required here: Solid Queue and Solid Cable poll continuously, so the compute never idles down even with no players.
- **Redis:** not included at launch; added only against a measured limit
- **Background jobs:** Solid Queue
- **Error tracking:** Sentry
- **Uptime monitoring:** Better Stack, on `/up`
- **Log shipping:** Better Stack (via rails_semantic_logger)
- **Transactional mail:** Brevo (SMTP)
- **Feature flags:** Flipper
- **AI client gem:** none. This project ships no AI features.
- **AI gateway:** not in use.
- **Linting:** RuboCop Rails Omakase
- **CI security scan:** Brakeman
- **Dependency audit cadence:** scheduled only, twice a week
- **Auto deployment:** on push to `main`
- **Editor:** VS Code
- **Local git hooks:** none (CI only)
