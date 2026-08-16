---
name: rails-stack
description: What this Rails 8 app is built out of and how those pieces are configured — the Gemfile and each gem's initializer, the non-obvious settings in `config/`, the Dockerfile, and the Kamal deploy file, the local development environment (Docker Postgres, dartsass, devcontainers), and which gem to reach for when a new need appears. Load when adding / removing / updating / choosing a gem, when touching anything in `config/`, the Dockerfile, or Kamal/deploy configuration, when wondering why an existing setting is the way it is, when deciding whether a problem needs a gem at all, or when local dev is broken (Postgres won't connect, CSS won't compile, `bin/dev` won't start). Use even when the question sounds casual — "should we add something for soft deletion", "why is region hardcoded in storage.yml", "why does force_ssl redirect-loop", "my dev database won't start" all match. Covers scaling past the Postgres-only launch setup too (Redis, Sidekiq, AnyCable). For the one-time path from a fresh fork to a deployed site, see `rails-setup` instead; this skill covers the app as it stands and as it grows.
---

# rails-stack

The durable half of how this application is assembled: its dependencies, their
configuration, and the local environment they run in. Unlike `rails-setup` —
which is a one-time runbook that gets deleted once the site is live — this
skill stays useful for the life of the project.

## Load when

| You're doing... | Read |
|---|---|
| Changing anything in `config/`, the `Dockerfile`, or the Kamal deploy file — or asking why a setting is the way it is | `references/configuration.md` |
| Configuring a gem that's already in the Gemfile — initializers, generators, integration points | `references/gems.md` |
| Deciding whether to add a gem, or which one, for a need the app has just grown | `references/gem-shortlist.md` |
| Updating gems, or hitting the 3-day publish cooldown / a lockfile `PLATFORMS` change | `references/gems.md` § top |
| Local dev is broken — Postgres, dartsass, `bin/dev`, devcontainers, spec environment mismatch | `references/local-dev-troubleshooting.md` |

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

## Related skills

- `rails-setup` — the one-time fork-to-production runbook. Points into this
  skill for gem configuration.
- `strong-migrations-pg18` — writing migrations. The `strong_migrations` gem's
  own initializer is configured here; everything about *using* it is there.
- `rails-testing` — the spec suite and the four CI gates. Test-only gems are
  configured here, but how to run and debug specs is there.
