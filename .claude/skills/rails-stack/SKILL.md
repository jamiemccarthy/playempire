---
name: rails-stack
description: What this Rails 8 app is built out of and how those pieces are configured — the Gemfile and each gem's initializer, the non-obvious settings in `config/`, the Dockerfile, and the Kamal deploy file, the local development environment (Docker Postgres, dartsass, devcontainers), and which gem to reach for when a new need appears. Load when adding / removing / updating / choosing a gem, when touching anything in `config/`, the Dockerfile, or Kamal/deploy configuration, when wondering why an existing setting is the way it is, when deciding whether a problem needs a gem at all, when configuring a gem that is already here (pagy, flipper, rack-attack, database_consistency, strong_migrations, mission_control-jobs, sentry-rails, rails_semantic_logger, foreman, Resend or Brevo, bullet), or when local dev is broken (Postgres won't connect, CSS won't compile, `bin/dev` won't start). Use even when the question sounds casual — "should we add something for soft deletion", "why is region hardcoded in storage.yml", "why does force_ssl redirect-loop", "my dev database won't start" all match. Covers scaling past the Postgres-only launch setup too (Redis, Sidekiq, AnyCable).
---

# rails-stack

The durable half of how this application is assembled: its dependencies, their
configuration, and the local environment they run in. It covers the app as it
stands and as it grows, rather than how it was first built.

## Reading this skill in a forked project

This skill describes rails-base's arrangement, and it states several of those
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
  images in `.github/workflows/ci.yml`, into `strong_migrations.target_version`
  if that initializer is present, and into the name of the
  `strong-migrations-pg18` skill.
- **File storage is R2.** `grep -n 'service:' config/storage.yml`. `region:
  auto` and `force_path_style: true` exist for R2 and are wrong against real
  S3.
- **Image processing is vips.** `grep -n 'vips\|mini_magick' Gemfile`.
  Switching to mini_magick takes coordinated edits across the Gemfile,
  `config/application.rb`, the Dockerfile, and *both* `Install packages` steps
  in `.github/workflows/ci.yml`.

## Load when

| You're doing... | Read |
|---|---|
| Changing anything in `config/`, the `Dockerfile`, or the Kamal deploy file — or asking why a setting is the way it is | `references/configuration.md` |
| Configuring a gem that's already in the Gemfile — initializers, generators, integration points | `references/gems.md` |
| Deciding whether to add a gem, or which one, for a need the app has just grown | `references/gem-shortlist.md` |
| Updating gems, or hitting the 3-day publish cooldown / a lockfile `PLATFORMS` change | `references/gems.md` § top |
| Local dev is broken — Postgres, dartsass, `bin/dev`, devcontainers, spec environment mismatch | `references/local-dev-troubleshooting.md` |
| Generating or transforming images — what fonts the production image has, ruby-vips metadata, joining many frames without exhausting memory | `references/image-processing.md` |

## What each reference names

The table above routes by what you are doing. This routes by name, so that
searching this file for a gem or a service lands you in the right reference.
A name appearing here means the file says something specific about it — as a
section of its own, or as one row of a table.

**`references/gems.md`** — the gems already in the Gemfile that need
configuring, plus the mechanics of updating them (the publish cooldown,
`Gemfile.lock` platforms). By name: pagy, flipper, mission_control-jobs,
strong_migrations, sentry-rails, rails_semantic_logger, rack-attack, simplecov
with webmock and email_spec, database_consistency (what `-g` writes, and how a
silencing entry has to be keyed), foreman, Resend or Brevo with letter_opener
in development, aws-sdk-s3, bullet and `strict_loading`, brakeman, rubocop,
dotenv-rails, and the opt-in set — ahoy_matey, pghero, rails-pg-extras,
refrigerator, seed_dump, rotp.

**`references/configuration.md`** — Active Storage against R2, assets and the
Docker build, background jobs, `config/database.yml` and what `DATABASE_URL`
does and does not reach, `force_ssl` and `config.hosts` and the `/up`
health check, Cloudflare and the origin firewall, receiving mail through
Cloudflare Email Routing (and the SPF record it shares with the sending side),
secrets (which tier of GitHub
secret a job can read, per-environment credentials), and logging.

**`references/gem-shortlist.md`** — candidates for needs the app has not had
yet, starting with what Rails 8 already answers without a gem. By name: discard,
pg_search, scenic, store_attribute and store_model, groupdate,
postgresql_cursor, data_migrate, action_policy, pay, retriable, nanoid,
view_component, roadie-rails, ruby_llm / anthropic / openai, isolator, and the
set for outgrowing a single Postgres — sidekiq, good_job, anycable-rails,
yabeda, redlock.

**`references/local-dev-troubleshooting.md`** — the Docker Postgres container,
dartsass, devcontainers, testing the production image on Apple Silicon,
`EnvironmentMismatchError`, `AEAD authentication tag verification failed`, port
5000 and AirPlay, a dev server that won't die (and the orphans it leaves),
`kamal setup` failures, missing libvips, and `benchmark` no longer shipping with
Ruby.

**`references/image-processing.md`** — which fonts the production image has,
setting metadata through a `mutate` block, and joining many frames without
exhausting memory.

## Before adding a gem

CLAUDE.md's bar, restated because it's the whole point of the shortlist:

1. Is this in Rails core already? (Often yes — see the "no gem needed" rows in
   `references/gem-shortlist.md`.)
2. Can 50 lines do it?
3. Is it actively maintained, minimal in dependencies, widely used?

Red flags: no release in a year, many unanswered issues, under 10K downloads a
day, incompatible with Rails 8, or it wants an architecture change.

Check the release history rather than assuming. Two gems that look equivalent
in a blog post can be four years apart in their last release, and a gem that
was the obvious pick in 2021 may have been superseded by something in Rails
itself.

## After changing a stack choice

Dropping a service, switching mail providers, moving off Postgres 18 — the
code half of a change like that announces itself, because something breaks or
a grep comes back empty. The instructions do not. Skills, `CLAUDE.md` and
`README.md` go on describing the old choice as fact, and later sessions read
them as fact. So once the change lands, spend a few minutes on the prose:

```bash
git grep -nEi "Sentry" -- '.claude/skills' 'CLAUDE.md' 'README.md' 'docs' \
  ':!docs/PROJECT_ADR.md'
```

`docs/PROJECT_ADR.md` is excluded because naming an option the project
rejected is exactly what that file is for.

A hit is not itself a problem — a sentence may be conditioning correctly, or
naming the thing as the road not taken. Ask one question of each: **does this
sentence assert the thing, or condition on it?** Then one of four fixes:
delete it, swap in the new choice, add the "if", or leave it alone.

Adding the "if" is usually the better repair, and not only for tidiness. A
conditional sentence stays correct the next time the answer changes, and it
tells the reader that an answer exists to be looked up — `CLAUDE.md`'s
`## Project environment` section is where to look it up.

## Related skills

- `strong-migrations-pg18` — writing migrations. The `strong_migrations` gem's
  own initializer is configured here; everything about *using* it is there.
- `rails-testing` — the spec suite and the four CI gates. Test-only gems are
  configured here, but how to run and debug specs is there.
