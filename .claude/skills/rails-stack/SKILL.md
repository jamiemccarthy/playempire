---
name: rails-stack
description: How this Rails 8 app's dependencies and config are set up and why — Gemfile and gem initializers, `config/`, the Dockerfile, Kamal deploy config, and local dev (Docker Postgres, dartsass, `bin/dev`). Load when adding, removing, updating, or choosing a gem; checking for security notices, or handling a vulnerable gem or a Dependabot alert; upgrading Ruby; configuring an installed gem (pagy, flipper, rack-attack, sentry-rails, rails_semantic_logger, strong_migrations, database_consistency, mission_control-jobs, bullet, Brevo over SMTP); touching `config/`, the Dockerfile, or `config/deploy.yml`; asking why a setting is the way it is; when local dev is broken; or when outgrowing Postgres-only (Redis, Sidekiq, AnyCable). Casual phrasings count — "should we add something for soft deletion", "why does force_ssl redirect-loop", "my dev database won't start".
---

# rails-stack

The durable half of how this application is assembled: its dependencies, their
configuration, and the local environment they run in. It covers the app as it
stands and as it grows, rather than how it was first built.

## Reading this skill in a forked project

This skill describes the template's arrangement, and it states several of those
choices flatly, because they were unqualifiedly true the day it was written. A
project that has grown may have inverted any of them — and the flat version is
the one a later session will follow without re-deriving it. Four to check
before acting on a strongly worded statement here:

- **The Solid trio runs against the primary database.**
  `grep -n -B2 -A3 connects_to config/application.rb`. Everything here that
  says those blocks belong in `config/application.rb` and never in an
  environment file assumes one database. Splitting the queue or the cache onto
  its own is a normal thing to do as a project grows, and it changes the
  answer.
- **Postgres is 18, with pgvector.**
  `bin/rails runner 'puts ActiveRecord::Base.connection.select_value("show server_version")'`.
  The major version is also written into the `pgvector/pgvector:pg18` service
  images in `.github/workflows/ci.yml`, into `ARG PG_MAJOR` in the `Dockerfile`
  (the version of `psql` and `pg_dump` in the production image), into
  `strong_migrations.target_version` if that initializer is present, and into
  the name of the `strong-migrations-pg18` skill.
- **File storage is R2.** `grep -n 'service:' config/storage.yml`. `region:
  auto` and `force_path_style: true` exist for R2 and are wrong against real
  S3.
- **Image processing is vips.** `grep -n vips Gemfile`.
  Switching to another processor takes coordinated edits across the Gemfile,
  `config/application.rb`, the Dockerfile, and *both* `Install packages` steps
  in `.github/workflows/ci.yml`.

## Load when

| You're doing... | Read |
|---|---|
| Changing anything in `config/`, the `Dockerfile`, or the Kamal deploy file — or asking why a setting is the way it is | `references/configuration.md` |
| Configuring a gem that's already in the Gemfile — initializers, generators, integration points | `references/gems.md` |
| Deciding whether to add a gem, or which one, for a need the app has just grown | `references/gem-shortlist.md` |
| Updating gems, or hitting the 3-day publish cooldown / a lockfile `PLATFORMS` change | `references/gems.md` § top |
| A Solid Queue update logs "Solid Queue has pending database migrations" | `references/gems.md` § Upgrading Solid Queue in an existing fork |
| The daily check for security notices, a failed Dependency Audit run, a vulnerable gem or Ruby version, or a Dependabot security PR, alert, or malware alert | `references/security-updates.md` |
| Bumping `json`, a `JSON::ParserError` on a duplicate key, or an `ArgumentError: wrong number of arguments (given 2, expected 1)` from a signed cookie or a `jsonb` column | `references/gems.md` § json 3 |
| Removing a gem | `references/gems.md` § After removing a gem |
| Upgrading Ruby, or CI fails with `Unavailable version ... for ruby on ubuntu-26.04` | `references/configuration.md` § The Ruby version: pinned locally, a series in CI |
| Logged client IPs are Cloudflare addresses, rack-attack banned a real visitor, or an `IpSpoofAttackError` | `references/configuration.md` § Cloudflare and the firewall (the middleware is `references/cloudflare_real_ip.rb`) |
| Jobs stopped running, `/up/jobs` answers 503, or adding a job that legitimately runs over an hour | `references/configuration.md` § Watching the queue from outside it |
| Reading a `config.x` setting with a fallback, or a `config.x` value that is never nil | `references/configuration.md` § `config.x` |
| Scheduled jobs filling the log, Thruster's request line, or a patch to a Rails log subscriber that has no effect | `references/configuration.md` § Log volume (installed here as `config/initializers/scheduled_job_logging.rb`; the template copy is `references/scheduled_job_logging/`) |
| Copying production tables into the development database | `references/production-data-in-development.md` |
| Writing or splitting a skill, trimming what a session loads, choosing MCP servers, or counting what Claude keeps getting wrong | `references/claude-sessions.md` |
| Running a read-only SQL query against production through Neon's MCP server | `references/querying-production.md` |
| Adding a step to a scheduled import that skips unchanged downloads | `references/configuration.md` § Adding a step to an existing import |
| Local dev is broken — Postgres, dartsass, `bin/dev`, devcontainers, spec environment mismatch, your own Chrome won't open after a test run; resetting a database; checking on a backgrounded `rails runner` job | `references/local-dev-troubleshooting.md` |
| A stack choice just changed (service dropped, provider switched, Postgres major bumped) and the docs may still describe the old one | `references/changing-a-stack-choice.md` |
| Generating or transforming images — what fonts the production image has, ruby-vips metadata, joining many frames without exhausting memory | `references/image-processing.md` |

## What each reference names

The table above routes by task; this list routes by name, so searching this
file for a gem or service lands in the right reference.

- **`gems.md`** — pagy, flipper, mission_control-jobs, strong_migrations,
  sentry-rails, rails_semantic_logger, rack-attack, simplecov / webmock /
  email_spec, database_consistency, foreman, Brevo / letter_opener,
  aws-sdk-s3, bullet and `strict_loading`, brakeman, rubocop, dotenv-rails;
  opt-in: ahoy_matey, pghero, rails-pg-extras, refrigerator, seed_dump, rotp.
  Also the publish cooldown and `Gemfile.lock` platforms.
- **`security-updates.md`** — bundler-audit, Dependabot, gems built into Ruby, Bundler itself
  (psych, json, openssl), overriding the cooldown for a fix, malware alerts.
- **`configuration.md`** — Active Storage and R2, assets in the Docker build,
  background jobs, `database.yml` vs `DATABASE_URL`, `force_ssl` / `config.hosts`
  / `/up`, Cloudflare and the origin firewall, Cloudflare Email Routing and SPF,
  core dumps, the two editors (Claude Code and opencode) and what each reads,
  opencode's Ruby language server, secrets tiers, logging.
- **`gem-shortlist.md`** — what Rails 8 does without a gem; discard, pg_search,
  scenic, store_attribute / store_model, groupdate, postgresql_cursor,
  data_migrate, action_policy, pay, retriable, nanoid, view_component,
  roadie-rails, ruby_llm / anthropic / openai, isolator; past Postgres-only:
  sidekiq, good_job, anycable-rails, yabeda, redlock.
- **`local-dev-troubleshooting.md`** — Docker Postgres, dartsass, devcontainers,
  the production image on Apple Silicon, `EnvironmentMismatchError`,
  `AEAD authentication tag verification failed`, port 5000 / AirPlay, a dev
  server that won't die, database reset, a backgrounded `rails runner` job
  that `pgrep` can't see, a leftover test Chrome that stops your own Chrome
  from opening, `kamal setup` failures, missing libvips, `benchmark`.
- **`image-processing.md`** — production fonts, metadata via `mutate`, joining
  many frames without exhausting memory.
- **`changing-a-stack-choice.md`** — after dropping a service, switching
  providers, or changing Postgres major version: finding the prose that still
  describes the old choice.

## Before adding a gem

Apply CLAUDE.md's "When to Add New Gems" bar, then check the actual release
history rather than assuming. Two gems that look equivalent in a blog post can
be four years apart in their last release, and a gem that was the obvious pick
in 2021 may since have been replaced by something in Rails itself.

## Related skills

- `strong-migrations-pg18` — writing migrations. The `strong_migrations` gem's
  own initializer is configured here; everything about *using* it is there.
- `rails-testing` — the spec suite and the four CI gates. Test-only gems are
  configured here, but how to run and debug specs is there.
