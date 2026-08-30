# Gem configuration

rails-base ships a Gemfile with most of these already in `bundle install`.
This file documents what each gem needs in terms of *configuration* —
generators to run, initializers to write, integration points to wire up.

## Supply-chain cooldown (Bundler ≥ 4.0.14)

rails-base's `Gemfile` opens with:

```ruby
source "https://rubygems.org", cooldown: 3
```

It tells Bundler to **refuse to install any gem version published less
than 3 days ago** — a quarantine window so a maliciously-published
version (e.g. via a hijacked maintainer account) has time to be noticed
and yanked before it lands in any developer's `bundle install`. After
three days the version becomes installable normally.

**Escape hatch** — when a known-exploited vulnerability gets a fresh
fix and waiting 3 days isn't acceptable, override per-gem:

```bash
bundle update <gem> --cooldown 0 --conservative
```

Use the escape hatch *only* after vetting the patch release notes /
diff — the cooldown exists for a reason and routinely bypassing it
defeats the protection.

## Gemfile.lock platforms hygiene

rails-base's `Gemfile.lock` is pinned to two `PLATFORMS`: `arm64-darwin-*`
(Apple Silicon dev) and `x86_64-linux` (the Hetzner VM and GHA runners).
That covers every realistic build target for this stack.

If `bundle install` or `bundle update` ever re-introduces the 32-bit
`arm-linux*` variants (Raspberry Pi / embedded targets — silently added
by some gems), strip them:

```bash
bundle lock --remove-platform arm-linux arm-linux-gnu arm-linux-gnueabihf arm-linux-musl arm-linux-musleabihf
```

This doesn't affect builds, just trims noise from the lockfile. A short
`PLATFORMS` block makes lockfile diffs scannable instead of buried under
five lines of irrelevant target chatter.

The split between **core** (always configure) and **optional** (mention,
let the user opt in) is opinionated. Core covers what almost any hobby
Rails project will want; optional are useful but not foundational.

## Core

### pagy (v43+)

In `app/controllers/application_controller.rb`:

```ruby
include Pagy::Method
```

Create `app/helpers/pagy_helper.rb`:

```ruby
module PagyHelper
  include Pagy::NumericHelpers
end
```

Do **not** include `Pagy::NumericHelpers` in `ApplicationHelper` — keep
that module for app-wide helpers like `cdn_image_url`. The dedicated
`PagyHelper` keeps concerns separate.

Note: Pagy 9+ replaced `Pagy::Backend` and `Pagy::Frontend` with
`Pagy::Method` and `Pagy::NumericHelpers`. Older docs may reference the
old names — they don't exist anymore.

Usage in controllers:

```ruby
@pagy, @records = pagy(Model.all)                                  # offset (default)
@pagy, @records = pagy(:keyset, Product.order(:created_at).all)    # keyset — much faster on large datasets
```

Keyset pagination is `O(log n)` per page regardless of how deep the
user scrolls; offset is `O(n)` and degrades on later pages. Use
keyset when the result set might exceed ~10,000 rows.

### flipper

```bash
rails generate flipper:active_record
rails db:migrate
```

Mount the UI in `config/routes.rb` later, behind auth (defer to the
rails-authentication skill):

```ruby
mount Flipper::UI.app(Flipper) => "/flipper"
```

Flag naming convention: prefix date-keyed flags with `f<YYYYMM>_` (e.g.
`:f202605_launched`). Keeps date-keyed flags namespaced from feature
flags.

### mission_control-jobs

Web UI to inspect, retry, and discard Solid Queue jobs. No generator and
no migration — it reads the `solid_queue_*` tables directly, so Phase 1's
`solid_queue:install` and the collapsed migration must have landed first.

Mount in `config/routes.rb` later, behind auth (defer to the
rails-authentication skill):

```ruby
mount MissionControl::Jobs::Engine, at: "/jobs"
```

The engine's controllers inherit from
`MissionControl::Jobs.base_controller_class`, default
`"::ApplicationController"`. Point it at whichever controller carries the
admin auth filter, and turn off the engine's own guard:

```ruby
# config/initializers/mission_control_jobs.rb
MissionControl::Jobs.base_controller_class = "Admin::BaseController"
MissionControl::Jobs.http_basic_auth_enabled = false
```

**Both lines are needed.** The engine includes an HTTP basic auth concern
unconditionally, and it runs on top of the base class's filters. While
it's enabled with no credentials set, it 401s every request, so `/jobs`
should stay locked out even behind working app auth. Make sure the mount
fails closed and does not expose the endpoint to the public.

**Set the dev queue adapter too, or the UI shows nothing locally.**
`MissionControl::Jobs.adapters` derives from
`config.active_job.queue_adapter || :async`, and `solid_queue:install`
only rewrites that line in `config/environments/production.rb`. For a
useful `/jobs` in development, add to
`config/environments/development.rb`:

```ruby
config.active_job.queue_adapter = :solid_queue
```

Confirm with `rails runner 'p MissionControl::Jobs.adapters.to_a'` →
`[:solid_queue]`, not `[:async]`.

### strong_migrations

```bash
rails generate strong_migrations:install
```

Edit `config/initializers/strong_migrations.rb`:

```ruby
StrongMigrations.target_version = 18  # match production Postgres major
```

Same file is a good place to add prod-only DB timeouts to
`config/database.yml`:

```yaml
production:
  connect_timeout: 5
  checkout_timeout: 5
  variables:
    statement_timeout: 5000  # ms
    lock_timeout: 5000       # ms
```

### sentry-rails

`config/initializers/sentry.rb` is the lasting copy — read it rather than
reconstructing it. `SENTRY_DSN` is set in `.env`.
Verify by raising `1/0` in `bundle exec rails console` — the event should
appear in the Sentry dashboard within a few seconds.

Copy the `before_send` hook along with the `Sentry.init` block; it is not
decoration. `send_default_pii = true` attaches the request body and the full
cookie jar to every event, and Sentry reads that body straight off Rack, so
`config.filter_parameters` gives it no protection. Without the hook, a failed
sign-in posts the plaintext password to Sentry and every event carries a
replayable session cookie.

### rails_semantic_logger

`config/initializers/semantic_logger.rb` is the lasting copy — read it
rather than reconstructing it, and see `references/configuration.md` § Logging
for the part that is easy to get wrong. Don't shortcut the setup: the
`appenders` block's `add` vs `add_server` choice (which controls whether specs
and rake tasks stay quiet) matters, and the production.rb cleanup (deleting the
default `log_tags` / `config.logger` lines) is easy to miss.

### rack-attack

`config/initializers/rack_attack.rb` is the lasting copy. Rails' stock initializer references
endpoints that don't exist, so this app replaced it outright.
Login/signup-specific throttles live in the rails-authentication skill, not
here.

The initializer assumes `request.remote_ip` is the real client IP. That only
works because of the `CloudflareRealIp` middleware in
`app/middleware/cloudflare_real_ip.rb`, which in turn is only safe because a
firewall rule restricts port 443 to Cloudflare's ranges — see
`references/configuration.md` § "Cloudflare and the firewall". Without that
chain intact, all rate limiting keys off Cloudflare's IPs and is useless.

### simplecov + webmock + email_spec

Add at the very top of `spec/rails_helper.rb`, BEFORE any other require:

```ruby
require "simplecov"
SimpleCov.start("rails") { minimum_coverage 0 } unless ENV["NO_COVERAGE"]
```

The `NO_COVERAGE` gate is not optional: `rake rspec:claude` runs with
`NO_COVERAGE=1` (`lib/tasks/rspec_claude.rake`) so its runs stay fast
and don't churn `coverage/`. Without the gate that has no effect, and
once the threshold is raised above 0 the task's runs can fail on it.

Start the threshold at 0 — a fresh fork has near-zero project code, so
any non-zero value fails the suite immediately. It is meant to be
raised as real code accumulates; the `rails-testing` skill says when.

After `require "rspec/rails"`:

```ruby
require "webmock/rspec"
WebMock.disable_net_connect!(allow_localhost: true)

require "email_spec"
require "email_spec/rspec"
```

### database_consistency

Finds places where the database schema and the model disagree — a
`validates :name, presence: true` with no `NOT NULL` on the column, a
`belongs_to` with no foreign key or index, a `validates_uniqueness_of` with
no unique index.

It runs in CI as the `schema_consistency` job and locally on demand:

```bash
bundle exec database_consistency            # report; exits non-zero on findings
bundle exec database_consistency -g         # write the todo file (see below)
```

It boots the app through `config/environment`, so it honors `RAILS_ENV` and
needs a migrated database to introspect. Locally that's development, so run
your migrations first. CI runs it against the test database right after
`db:test:prepare`.

`.database_consistency.yml` is committed and carries two kinds of entry: the
schemas this project doesn't own (the Solid trio, Flipper, Ahoy, Action Text,
Active Storage — findings there can't be acted on without diverging from the
gem) and the four checkers turned off for being opinionated rather than
defect-finding. Each has a comment saying why. Model keys accept `*` as a
wildcard, which is how `SolidQueue::*` covers a dozen tables in one line.

**Silencing a finding: pick the right mechanism.** If a checker is wrong for
this project everywhere, turn it off in `.database_consistency.yml` with a
reason. If it's a real finding you aren't fixing today, leave the checker on
and let `-g` write it into `.database_consistency.todo.yml`, which lists
current findings as disabled. The difference matters: the todo file keeps the
check live for new code while the backlog stays quiet, and the file's diff
shows what you took on. Both files are committed. The CI step names the todo
file with `-c`; a path that doesn't exist is skipped rather than erroring, so
a project that never generates one is fine.

**`-g` adds a file rather than replacing one.** The writer returns the first
name not already on disk — `.database_consistency.todo.yml`, then `todo1.yml`,
and so on to `todo100.yml`. A second `-g` therefore leaves the original
untouched and drops its output beside it, and both consequences are quiet: you
read the old file and conclude your fixes changed nothing, while CI goes on
passing `-c .database_consistency.todo.yml` and reading the stale backlog.
Delete before regenerating:

```bash
rm -f .database_consistency.todo.yml && bundle exec database_consistency -g
```

A `.database_consistency.todo1.yml` turning up in `git status` is the sign that
a regeneration went somewhere nothing reads.

**An entry is keyed model, then column, then checker.** The lookup walks those
three levels in order, so a checker name written directly under a model is read
as a *column* name, matches nothing, and leaves the checker on — no error, no
warning, and the entry looks right:

```yaml
# Does nothing: NullConstraintChecker is being read as a column name.
MyModel:
  NullConstraintChecker:
    enabled: false
```

The forms that work:

```yaml
MyModel:
  '*':                        # one checker, every column of this model
    NullConstraintChecker:
      enabled: false
  some_column:                # one checker, one column
    NullConstraintChecker:
      enabled: false
  some_association:           # association-level checkers key off the association
    ForeignKeyChecker:
      enabled: false

AnotherModel:
  enabled: false              # every checker, every column

DatabaseConsistencyCheckers:  # one checker, everywhere in the project
  ImplicitOrderingChecker:
    enabled: false
```

A key containing `*` is matched as a pattern at any level, which is what the
`SolidQueue::*` entries rely on, and an exact key beats a pattern — so `'*'`
and a named column can sit side by side under one model. The `'*'` row is what
turns a long per-column list into one line. Both behaviours checked against
database_consistency 3.0.11 in 2026-08.

Treat the report as a list to read, not a list to clear — some findings are
deliberate.

When a checker itself raises, the gem writes
`database_consistency_<timestamp>.txt` to the repo root and exits 1. That's
gitignored. The usual cause is mundane: no database, or migrations behind.

The `--autofix` flag edits models and writes migrations for you. Don't use it
on this project — it generates migrations that `strong_migrations` would
reject, and the fix for a missing `NOT NULL` on a populated table is a
multi-step backfill it won't produce (see the `strong-migrations-pg18`
skill).

### foreman

Already in rails-base's Gemfile under the `:development` group.

Create `Procfile.dev`:

```
web: bin/rails server
css: bin/rails dartsass:watch
worker: bin/jobs
```

The `worker: bin/jobs` line runs Solid Queue in dev. `bin/jobs` is
generated by `bin/rails solid_queue:install` (see SKILL.md Phase 1 §
"Solid stack install" — must run before this Procfile is used).
Without the worker line, jobs queue silently and never execute,
which the user typically notices only when an email or other async
side effect doesn't arrive.

Replace `bin/dev`:

```sh
#!/usr/bin/env sh
exec bundle exec foreman start -f Procfile.dev -p 3000 "$@"
```

The `-p 3000` is **load-bearing** — foreman defaults to port 5000, which
macOS AirPlay Receiver squats on. Without it, `bin/dev` fails with
EADDRINUSE on Apple hardware.

### Transactional email — Resend or Brevo + letter_opener

This is the sending half only. For an address people can write *to* — forwarded
to an existing inbox, no gem and no mailbox to run — see `configuration.md`
§ "Receiving mail with Cloudflare Email Routing", which also covers the SPF
record the two halves share.

Which provider this project uses (or that it sends no email at all) is recorded
in CLAUDE.md's `## Project environment` section. Dev always uses letter_opener
regardless of provider:

```ruby
# config/environments/development.rb
config.action_mailer.delivery_method = :letter_opener
```

Production mailer config (whichever provider) goes in `production.rb`, which
is the lasting copy.

**If the provider is Resend** (rails-base default):

Keep `gem "resend"` in the Gemfile and create
`config/initializers/resend.rb`:

```ruby
Resend.api_key = ENV["RESEND_API_KEY"]
```

**If the provider is Brevo**:

- Remove `gem "resend"` from the Gemfile (`bundle remove resend` or
  hand-edit, then `bundle install` to drop it from the lockfile).
- Delete `config/initializers/resend.rb` if present.
- No replacement gem needed — Action Mailer talks SMTP natively
  through the `mail` gem, which is already a Rails dependency.

**If the project sends no transactional email at all**:

Same removal steps as the Brevo branch (drop the gem and initializer).
Don't configure a delivery method in `production.rb`; Action Mailer's
default in production is `:smtp` pointed at localhost:25, which will
silently fail — that's the intended no-op behavior for a project that
opted out of email.

### aws-sdk-s3

In Gemfile:

```ruby
gem "aws-sdk-s3", require: false
```

`require: false` because Active Storage loads it on demand — eager-loading
slows boot for nothing.

### Rails-default-but-worth-mentioning

These ship pre-configured by `rails new` and rails-base; no setup needed
beyond confirming they're present:

- **brakeman** — `bin/brakeman` runs in CI.
- **rubocop-rails-omakase** — `bin/rubocop`, `bin/rubocop -a`.
- **bullet** (dev only) — N+1 detection in browser + logs. See below for
  what to add when it stops being enough.
- **dotenv-rails** — reads `.env`. Just `cp .env.example .env`.

### N+1 detection: bullet now, strict_loading later

Bullet is what a fresh project should use, and it needs no setup. It watches
Active Record associations, so alongside N+1 it also catches eager loading
you asked for and never used, and missing counter caches.

Because it works through associations, it can't see an N+1 built from plain
queries — `Model.find_by` called inside a loop issues no association load for
bullet to hook. It also reports by injecting into the page and the log, which
is a prompt to look, not a hard stop.

When the app is big enough that query counts start mattering, add Rails'
own `strict_loading` alongside it. No gem — it raises at the line that
lazily loaded an association, so there's no heuristic and no false positive.

Turn it on narrowly first. Any of these work, in widening order:

```ruby
belongs_to :account, strict_loading: true   # one association
User.strict_loading.where(active: true)     # one query
class User < ApplicationRecord              # one model
  self.strict_loading_by_default = true
end
```

Only then consider the global switch, in `config/environments/development.rb`
and `test.rb`:

```ruby
config.active_record.strict_loading_by_default = true
```

Going global on day one is the mistake to avoid — it requires every
association access anywhere to be preloaded, including in views and in
console sessions, and on a codebase still being shaped that's a lot of
friction for a problem you may not have.

Two settings worth knowing when you do:

- `ActiveRecord.action_on_strict_loading_violation` defaults to `:raise`.
  Set it to `:log` (via `config.active_record.action_on_strict_loading_violation`)
  to roll out across an existing codebase without breaking anything, then
  flip it back once the log is quiet.
- `strict_loading_mode` defaults to `:all`, which objects to *any* lazy
  association load. `:n_plus_one_only` narrows it to loads from a collection
   — the ones that actually multiply — and is the gentler starting point.

Leave it off in production, or at `:log`. A raise here turns a slow page into
a 500.

## Optional (mention, let the user opt in)

- **ahoy_matey** — analytics/visit tracking. `Ahoy.api = false` for
  server-side only (no JS payload).
- **pghero** — mount in routes behind auth.
- **rails-pg-extras** — `rails pg_extras:cache_hit` etc.
- **refrigerator** — `Refrigerator.freeze_core` at boot.
- **seed_dump** — `rails db:seed:dump` to export DB → seeds. CLI
  variants: `MODELS=User,Post` (specific models), `LIMIT=100` (cap per
  model). From the console: `SeedDump.dump(User, insert_all: true)`
  for faster bulk inserts, `upsert_all: true` to preserve IDs.
- **An LLM client** — the Gemfile ships none. Pick one from
  `gem-shortlist.md` § "AI and LLM clients"; `ai-features` covers the
  gateway, embeddings, and job handling around it.
- **rotp** — defer to `rails-authentication` skill (TOTP).
