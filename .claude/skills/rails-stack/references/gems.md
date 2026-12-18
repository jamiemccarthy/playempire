# Gem configuration

forty-dollar-rails ships a Gemfile with most of these already in `bundle install`.
This file documents what each gem needs in terms of *configuration* —
generators to run, initializers to write, integration points to wire up.

## Supply-chain cooldown (Bundler ≥ 4.0.14)

The template's `Gemfile` opens with:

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

## After a gem's major version changes

Some major versions change defaults without failing a spec or a deploy, so an
old initializer keeps working while doing something different. Do these checks
before committing a bump, whether it came from `bundle update`, a Dependabot
PR, or a hand edit of `Gemfile.lock`.

- **sentry-ruby moving from 6.x to 7.x.** Run
  `grep -nE 'send_default_pii|before_send|structured_logging' config/initializers/sentry.rb`.
  A `send_default_pii` line, or no `structured_logging.enabled = false`, means
  the initializer is still the 6.x shape: specs pass and the deploy is healthy,
  but 7.x then sends every SQL statement and controller action to Sentry as a
  log (376,008 entries in a week at zero traffic on one fork, as of
  2026-10-04), and `send_default_pii = true` switches on request bodies,
  cookies, and query params. Replace the initializer with the 7.x shape in
  § sentry-rails before committing.

## After removing a gem

Removing a gem can also remove a library the app uses without declaring.
Several libraries that used to come with Ruby itself are now separate gems,
among them `csv`, `base64`, `bigdecimal`, `logger` and `ostruct`. An app that
calls `require "csv"` with no `gem "csv"` line works only while some other gem
depends on `csv`. `bundle install` succeeds without it, and the `require` then
fails at runtime, possibly only on the one code path that needs it.

1. Read what left along with the gem: `git diff Gemfile.lock`.
2. Check those names against Ruby's own list, which gives the version each
   library moved out in:
   ```bash
   ruby -e 'puts Gem::BUNDLED_GEMS::SINCE.map { |name, version| "#{name} #{version}" }'
   ```
3. For each name on both lists, search the app for its `require` and its
   constant (`grep -rnE 'require "csv"|\bCSV\b' app lib config db spec`). Give
   any that the app uses its own line in the `Gemfile`.

## Upgrading Solid Queue in an existing fork

A Solid Queue update can add tables or columns. A fork that ran
`solid_queue:install` on the older version doesn't have them, and the
dispatcher logs this once at startup:

```
DEPRECATION WARNING: Solid Queue has pending database migrations. To get the new migration files, run:
  rails solid_queue:update
```

The suggested command doesn't fit a fork as printed, for two reasons:

1. **It defaults to `--database queue`**, and writes its migration into a
   separate queue database's migrations path. Forks keep Solid Queue in the
   primary database, so run `bin/rails solid_queue:update --database primary`.
2. **strong_migrations rejects what it generates** when the migration indexes
   an existing table without `algorithm: :concurrently`. Split the file in two:
   - an ordinary migration with the `add_column` and `create_table` calls,
     foreign keys declared inside the `create_table` blocks (accepted without
     `safety_assured`);
   - a second migration holding only `disable_ddl_transaction!` and the
     `add_index ... algorithm: :concurrently` calls.

   The gem's `if_not_exists: true` options can go: a fork's collapsed install
   migration is a fixed copy, so a fresh database never has these tables
   before this migration runs. The `strong-migrations-pg18` skill's
   § "Safe form: concurrent index in a transaction-less migration" has the
   second migration's shape.

Then follow the `strong-migrations-pg18` skill's § "Verifying the migration before committing":
migrate development and test, and refresh the schema cache with
`bin/rails db:schema:cache:dump`. Deploys apply the migrations through
`db:prepare`.

First worked case, solid_queue 1.7.0 (2026-10-09): batches, which add
`solid_queue_batches`, `solid_queue_batch_executions`, and an indexed
`solid_queue_jobs.batch_id`. Nothing breaks without them until Solid Queue 2.0,
except `SolidQueue::Batch.enqueue`, which raises
`SolidQueue::Batch::PendingMigrations`. A fork created on 1.7 or later already
has them, because `db/queue_schema.rb` includes them and goes into the
collapsed install migration.

## Security updates from Dependabot

The GitHub repo has Dependabot alerts and security updates turned on
(checked 2026-10-04 with `gh api repos/{owner}/{repo}/vulnerability-alerts`,
which answers 204, and `.../automated-security-fixes`). Whether malware alerts
and grouping are also on is shown at the repo's Settings → Advanced Security.
There is deliberately **no** `.github/dependabot.yml`: that file only
configures *version* updates, a PR for every new release, and routine upgrades
here are done by hand when wanted.

So every Dependabot PR is a security fix. With grouping on, there is one PR per
package type — one for gems, one for GitHub Actions — covering every vulnerable
package at once.

**When one arrives:**

1. Let CI run on it. A red PR is not safe to merge because it is a security
   fix.
2. Read the diff: `gh pr diff <number>`. A gem PR should change only
   `Gemfile.lock`; an Actions PR only files under `.github/workflows/`.
   Anything else is a reason to stop and look.
3. If the PR moves a gem across a major version, do the matching check in
   § "After a gem's major version changes" above.
4. Merge it. Merging to `main` deploys, so the user merges, not Claude.
   Claude can check the diff and CI results and report back.

**The "compatibility N%" badge on the PR is not about this repo.** It is the
share of CI runs that passed in *other* public repositories that made the same
version bump, and it often rests on a handful of runs (the badge doesn't say
how many). Judge the PR by this repo's own CI and the gem's changelog. A low
score is a reason to read the changelog, not a reason to hold a security
update. (GitHub Docs, "About Dependabot security updates" § compatibility
scores, checked 2026-11-13.)

GitHub closes the PR by itself if the same update lands another way (for
example a `bundle update --conservative <gem>` committed by hand).

**The cooldown does not protect these PRs.** Dependabot resolves versions with
its own Bundler, which is not expected to apply this Gemfile's `cooldown: 3`, so
its PR can lock a version published hours ago. That is exactly the situation
the cooldown's escape hatch above describes: read the release notes and the
upstream diff before merging a version less than 3 days old. If CI or a local
`bundle install` then refuses the version because of the cooldown, that is
the same escape hatch. Nobody had watched this happen yet when this was
written (2026-09-23), so treat the first such PR as the test.

**An alert with no PR** means no fixed version exists yet. List them with:

```bash
gh api repos/{owner}/{repo}/dependabot/alerts --jq '.[] | select(.state=="open") | "\(.security_advisory.severity) \(.dependency.package.name): \(.security_advisory.summary)"'
```

Read the advisory for a workaround, and check back.

**A malware alert** means a version in the lockfile is known to be
malicious, not merely buggy. It runs code during `bundle install`, on the
laptop and in CI, where secrets are reachable. Treat it as an incident:
remove the version, then follow the `rails-secrets` skill on what that
code could have read and what to rotate.

**GitHub Actions versions now only move by hand** (or when an advisory
triggers a PR). Nothing opens a PR for a routine new release, so bump the pins
in `.github/workflows/` occasionally, and whenever GitHub announces it is
retiring a version an action depends on.

## json 3

The `Gemfile` has no `json` line. activesupport depends on json, so the bundle
carries json 3 (3.1.0 in the lockfile as of 2026-12-16), not Ruby 4.0's
built-in 2.x. That works only because the `rails` requirement is `~> 8.1.4`.

Rails 8.1.3 and earlier break on json 3 on essentially every request, and do
not say so in their gemspec. A project still on one of them needs
`gem "json", "< 3"` in its `Gemfile`. Two Rails call sites pass parse options
in a shape json 3 rejects (it made options keyword-only and raises on ones it
doesn't recognize):

| Call site | What it does | json 3 says |
|---|---|---|
| `ActiveSupport::JSON.decode` | `::JSON.parse(json, options)` — positional | `wrong number of arguments (given 2, expected 1)` |
| `ActiveRecord::Coders::JSON#load` | passes `escape: false`, a *generate* option, into parsing | `unknown keyword: escape` |

The first is reached by every signed cookie and every `jsonb` column read. Both
are fixed in **Rails 8.1.4**. If either error ever shows up, check the Rails
version before anything else.

`rubocop` through 1.89 requires `json (~> 2.3)` on its own (1.90 relaxed it to
`>= 2.3`), so an older rubocop holds json at 2.x even with no pin in the
`Gemfile`. Don't read the version in the lockfile as proof the app runs json 3
without checking rubocop's.

**json 3 refuses duplicate keys and comments when parsing.** `{"a":1,"a":2}`
raises `JSON::ParserError` (json 2 returned `{"a" => 2}`, keeping the last
value silently); so does a `//` comment. That matters only for JSON the app
did not write — a third-party feed or webhook body (`grep -rln "JSON.parse"
app/ lib/`). Anything that came out of `to_json` is fine. For an outside feed,
raising is usually what you want, because the alternative is a wrong number
with nothing in the logs. The check is whether that feed has ever repeated a
key. Pass `allow_duplicate_key: true` only on purpose, at one call site, after
deciding what a repeat should do there — for example, report it to Sentry and
keep the last value so one odd row doesn't stop an import.

**`ActiveRecord::Coders::JSON.new` changed signature in 8.1.4**, from a
positional options hash to `encode_options:` / `decode_options:` keywords.
Rails constructs it for you when you declare a `jsonb` column or use Active
Record Encryption, so this only bites a project that names the class itself,
as in `serialize :payload, coder: ActiveRecord::Coders::JSON.new(...)`. Check
with `grep -rn "Coders::JSON" app/ lib/` — a fresh fork has no hits.

## Gemfile.lock platforms hygiene

The template's `Gemfile.lock` is pinned to two `PLATFORMS`: `arm64-darwin-*`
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

Mounted at `/admin/jobs` in `config/routes.rb`.
`config/initializers/mission_control_jobs.rb` sets the engine's base controller
to `Admin::BaseController`, so it needs a signed-in admin, and turns off the
engine's own guard (`http_basic_auth_enabled = false`).

**Both lines are needed.** The engine includes an HTTP basic auth concern
unconditionally, and it runs on top of the base class's filters. While
it's enabled with no credentials set, it 401s every request, so `/admin/jobs`
stays locked out even behind working app auth. Make sure the mount
fails closed and does not expose the endpoint to the public.

The UI reads the queue named by `config.active_job.queue_adapter`, which is
`:solid_queue` in both `config/environments/development.rb` and `production.rb`.
In the test environment it falls back to `:async` and lists nothing, though
`/admin/jobs` still answers 200 for an admin (`spec/requests/admin_spec.rb`,
checked 2026-12-18 on mission_control-jobs 1.3.1). A spec that needs it to list
real jobs has to set `config.mission_control.jobs.adapters = [ :solid_queue ]` in
`config/application.rb`; the engine reads that setting before
`config/initializers/` runs.

Paths under the mount (mission_control-jobs 1.3.1, 2026-11-26): the root is
the queue list, and the failed jobs are at `/admin/jobs/failed/jobs`
(`mission_control_jobs.jobs_path(status: :failed)` from a host app view).
`mission_control_jobs.root_path` renders with a trailing slash (`/admin/jobs/`).
A signed-out request gets the base controller's own redirect to sign-in.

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

**The initializer returns early in test, and without a DSN.** A `SENTRY_DSN`
in `.env` is loaded by a local `RAILS_ENV=test` run as well, and `.env` is not
environment-scoped, so without the guard Sentry initializes during the suite
and `traces_sample_rate` fires on some fraction of examples. webmock blocks the
outbound request, and the failure lands on whichever example happened to be
running, with a backtrace in ActiveRecord or ActionController rather than in
any spec — pass or fail then depends on the seed, which reads as a flake. A
spec that needs to assert on Sentry should stub `Sentry.capture_exception`.

**What Sentry collects is declared, not scrubbed after the fact.** On
sentry-ruby 7.x (this project is on 7.0.0 as of 2026-09-05) the initializer
sets `config.data_collection.*` and there is no `before_send` hook. Three
things about that block are worth knowing before editing it:

- **Never add `send_default_pii` back.** It is deprecated in 7.0 and removed in
  8.0, and its writer is not a flag — it rebuilds the whole `data_collection`
  object (`configuration.rb:633-636`), so assigning it after any
  `data_collection` line silently discards every one of them. Nothing warns.
- **The starting point is restrictive, so the block lists what the app adds
  back.** `Configuration#initialize` runs `self.send_default_pii = false`,
  which applies `DataCollection.backfill`'s restrictive branch: cookies off,
  bodies empty, query params off, `database_query_data` off, headers on a deny
  list, and `user_info` off. Deleting a line from the initializer makes Sentry
  collect less, never more. The corollary is that a project upgrading from 6.x
  where `send_default_pii = true` was doing the work loses user context on
  upgrade with no signal, and has to turn `user_info` back on deliberately.
- **Keys are filtered whatever the mode.**
  `DataCollection::KeyValueCollection::SENSITIVE_DENY_LIST` — `token`,
  `secret`, `key`, `password`, `jwt`, `bearer`, `cookie` and more — is applied
  above the mode setting, which is what keeps `Authorization` and `Cookie`
  headers out of events without a hand-written hook.

**Request bodies stay off even though 7.0 filters them.** Key filtering is not
a reason to collect a body: a filtered body still carries every key *not* on
the deny list, which on a signup form is the email address and the name, and
none of that helps diagnose an exception.

**A note on the old 6.x warning.** Earlier versions of this file said that
without the scrubbing hook "a failed sign-in posts the plaintext password to
Sentry". On 6.x the value did cross the network, but that sentence predicted a
readable password in the dashboard, which is not what a reader would find:
Sentry projects ship with Data Scrubber and Use Default Scrubbers on, and
`password` is on the default list, so it arrived and was stored as
`[Filtered]` (checked against a live project 2026-09-04; the Sentry dashboard
is authoritative and this default can change). On 7.0 the field no longer
crosses the wire at all. Server-side scrubbing is still only a backstop —
it is a third-party toggle applied after the data has left, matching on field
*name* only — which is why the collection settings above are the layer to get
right.

**Structured logging is a decision, and 7.0 changed the default.**
`config.rails.structured_logging.enabled` defaults to `true`
(`sentry-rails/configuration.rb:227`), and the railtie then attaches
subscribers for `sql.active_record` and controller actions — so **every query
the app runs becomes an outbound structured log**, on a version bump that reads
as routine. There is no `enable_logs` flag any more. This project sets it to
`false` because logs already go to BetterStack; a project with no other log
pipeline may well want them on. Either way, decide rather than inherit — the
first signal otherwise is the ingest bill.

**Turning structured logging off does not blind Sentry to Action Cable.** The
two are separate mechanisms, and it is easy to assume otherwise. The railtie
wires an Action Cable extension unconditionally, with no flag in front of it
(`sentry-rails/lib/sentry/rails/railtie.rb:34`, `before: :eager_load!`), so on
this project Sentry still wraps every connect, disconnect, subscribe,
unsubscribe and channel action in a transaction named `Channel#action` with the
operation `websocket.server`, and captures exceptions raised inside them at full
rate. What `structured_logging.enabled = false` switches off is the separate
per-action *log line*, which is what the event-name map in
`configuration.rb:112-117` feeds.

Two limits on what that buys you. The transactions are sampled at
`traces_sample_rate`, so on a low-traffic app they are a shape over time rather
than a per-event record. And the whole extension short-circuits when Sentry is
not initialized — which here means the test suite and any development machine
without a `SENTRY_DSN`, per the guards at the top of the initializer. Sentry
also sees only duration and errors: whether broadcasts are actually being
delivered, how late, and to how many clients are not visible to it. For those,
see the `rails-turbo` skill's `references/cable-monitoring.md`.

Do not read the 7.0 changelog's pairing of logs and metrics as symmetrical.
`Sentry::Metrics.count` / `.gauge` are explicit calls with no automatic
instrumentation, so removing `enable_metrics` made the capability always
available, not always emitting. An app that calls none sends none.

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
A bounded numericality validator with no CHECK constraint is reported too;
its fix is a migration (`strong-migrations-pg18` skill, Rejection #6).

It runs in CI as the `schema_consistency` job and locally on demand:

```bash
bundle exec database_consistency -c .database_consistency.todo.yml   # report; exits non-zero on findings
bundle exec database_consistency -g                                  # write the todo file (see below)
```

`-c` adds the todo file to `.database_consistency.yml`, which the gem always
loads. Leave it off and every finding parked in the todo file is reported
again (database_consistency 3.0.11, checked 2026-10-27).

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

**Satisfying `MissingUniqueIndexChecker` when the validator is conditional.**
The sections above cover silencing a finding. This one is about fixing it, in
the shape that any app with a state machine eventually hits:

```ruby
validates :name, uniqueness: { scope: :campaign_id, case_sensitive: false }, if: :drafted?
```

The obvious answer — a partial unique index whose `WHERE` mirrors `drafted?` —
does not satisfy the checker, and the reason is not guessable. Three things
have to line up, and getting two of three leaves the finding in place with no
clue why. Verified against database_consistency 3.0.11 on Postgres 18.

1. **An `if:` guard produces no SQL, so add an explicit `conditions:`.**
   `Helper#uniqueness_validator_guard_sql` (`helper.rb:320`) derives SQL from
   `allow_nil` and `allow_blank` only. An `if:` yields nothing, so
   `validator_where` is `nil`, and `conditions_match_index?` then hits
   `return false if validator_where.nil? || index_where.blank?`
   (`helper.rb:184`) for any index that has a `WHERE`.

   ```ruby
   validates :name,
     uniqueness: {
       scope:          :campaign_id,
       case_sensitive: false,
       conditions:     -> { where(state: DRAFTED_STATES) }
     },
     if: :drafted?
   ```

   This is worth doing on its own merits. Without `conditions:`, Rails'
   uniqueness query scans **all** rows — including the states the partial index
   excludes — so the validator and the index disagree about what uniqueness
   means. Adding it makes them agree.

   Do **not** "fix" it instead by dropping the index's `WHERE`. If the excluded
   rows are allowed to collide — pending records built from user-supplied
   names, say — a full unique index turns that into a 500.

2. **Spell the index predicate with `::text` casts.** `Helper#normalize_sql`
   strips casts with `/::\w+/` (`helper.rb:207`) — one word — so
   `::character varying` leaves a stray ` varying` behind and the
   `= ANY (ARRAY[...])` → `IN (...)` rewrite downstream never matches. Measured,
   same predicate written two ways:

   ```
   WHERE state IN ('draft','canon')
     stored:      ((state)::text = ANY ((ARRAY['draft'::character varying, ...])::text[]))
     normalized:  ((state) = ANY ((ARRAY['draft' varying, 'canon' varying])[]))   # broken

   WHERE state::text = ANY (ARRAY['draft'::text,'canon'::text])
     stored:      ((state)::text = ANY (ARRAY['draft'::text, 'canon'::text]))
     normalized:  ((state) = ANY (ARRAY['draft', 'canon']))                       # matches
   ```

   So write the migration's `where:` in the second form.

3. **`lower()` expression indexes are fine — that is not the problem.** Worth
   stating because it is the natural wrong guess.
   `Helper#wrapped_attribute_name` emits `lower(name)` for
   `case_sensitive: false` (`helper.rb:339`), and `extract_index_columns`
   strips casts off expression indexes (`helper.rb:91`), so a
   `(scope, lower(name))` unique index matches. citext is not the answer
   either: `CaseSensitiveUniqueValidationChecker` only fires on citext columns
   at all, and switching costs a table rewrite while leaving the mismatch above
   untouched.

**A gem that rewrites SQL in the test environment breaks this checker.** The
comparison renders `conditions:` with `.to_sql` and string-matches the
predicate, and `conditions_where_sql` (`helper.rb:149`) splits on `WHERE` and
keeps everything after it — so anything appended to the query lands inside the
captured predicate. A gem that randomizes ordering by adding
`ORDER BY RANDOM()` to unordered relations is the case to watch for. The
symptom is distinctive and worth recognizing: the `schema_consistency` job
fails in CI while passing locally, naming models whose index demonstrably
exists. forty-dollar-rails ships no such gem; this is a caveat for a fork that adds
one.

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

Already in the template's Gemfile under the `:development` group.

Create `Procfile.dev`:

```
web: bin/rails server
css: bin/rails dartsass:watch
worker: bin/jobs
```

The `worker: bin/jobs` line runs Solid Queue in dev. `bin/jobs` is
generated by `bin/rails solid_queue:install`.
Without the worker line, jobs queue silently and never execute,
which the user typically notices only when an email or other async
side effect doesn't arrive.

Replace `bin/dev`:

```sh
#!/usr/bin/env sh
exec bundle exec foreman start -f Procfile.dev -p 3064 "$@"
```

Use the project's own web port (3000 here — the `PORT` fallback in
`config/puma.rb`). The `-p` is **load-bearing** twice over:
foreman sets `PORT` for the web process from it, which overrides the
fallback in `config/puma.rb`, so the two must agree; and without it
foreman defaults to port 5000, which macOS's AirPlay Receiver holds, so
`bin/dev` fails with EADDRINUSE on Apple hardware.

### Transactional email — Brevo + letter_opener

This is the sending half only. For an address people can write *to* — forwarded
to an existing inbox, no gem and no mailbox to run — see `configuration.md`
§ "Receiving mail with Cloudflare Email Routing", which also covers the SPF
record the two halves share.

This project uses Brevo over SMTP — recorded in CLAUDE.md § Third-Party Services
and § Authentication. Dev uses letter_opener:

```ruby
# config/environments/development.rb
config.action_mailer.delivery_method = :letter_opener
```

Production's mailer config is in `production.rb`, which is the lasting copy.

Action Mailer talks SMTP to Brevo natively through the `mail` gem, which Rails
already depends on, so no mail gem is in the Gemfile.

**On Brevo, a From address needs its domain authenticated, and nothing per
address.** Domain authentication — SPF / DKIM / DMARC, once per sending
domain — is on Brevo's Domains page (`app.brevo.com/senders/domain/list`).
For mail through the SMTP relay, which is how this app sends, that is enough.
As of 2026-10-03, on an account shared by several projects, a message from an
address at a newly authenticated subdomain, with no entry on the Senders page
(`app.brevo.com/senders/list`), was accepted by `smtp-relay.brevo.com` and
delivered to Gmail with SPF, DKIM and DMARC all passing. Two other addresses
had done the same since 2026-08. That test covers relay mail only: Brevo may
want a Senders entry for campaigns or its REST API, and it could change the
rule.

A second sending identity — a bulk-mail address kept apart from transactional
mail, say — usually means a new subdomain, and that is the part that gets
missed: nothing fails until its mailer runs in production. Authenticate the new
subdomain at the same time as its DNS records, then send a test from every From
address the app uses, in production:

```ruby
# kamal console. Rails 8.1 has no class-level ActionMailer::Base.mail, so build
# the message with the mail gem and hand it the app's SMTP settings.
m = Mail.new(from: "App <no-reply@mail.example.com>", to: "you@example.com",
             subject: "SMTP test", body: "test")
m.delivery_method(:smtp, ActionMailer::Base.smtp_settings)
m.deliver
```

A `535 5.7.8 Authentication failed` means the SMTP login or key is wrong (next
paragraph); it says nothing about the From address.

**Brevo's SMTP key and API key are not interchangeable.** The SMTP key is the
password for `smtp-relay.brevo.com` (`smtp_settings[:password]`, held as
`BREVO_SMTP_KEY`); the API key is for Brevo's REST API and dashboard tooling.
Confirming one works is no evidence about the other. A `535` from
`Net::SMTP` means regenerate the **SMTP key** specifically — SMTP & API
settings, SMTP tab — not an API key. Brevo also deactivates an SMTP key after
three months unused (as of 2026-11-23), so a 535 can appear with nothing
changed. The `deploy-and-verify` skill's `references/secrets-in-production.md`
§ "A provider rejects the credential" covers checking which key production
holds and putting a new one in place.

### aws-sdk-s3

In Gemfile:

```ruby
gem "aws-sdk-s3", require: false
```

`require: false` because Active Storage loads it on demand — eager-loading
slows boot for nothing.

### Rails-default-but-worth-mentioning

These ship pre-configured by `rails new` and forty-dollar-rails; no setup needed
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
  server-side only (no JS payload). With `track_bots` at its default (false),
  a request with no user agent counts as a bot and records no visit (ahoy_matey
  5.5.0, checked 2026-10-27). Request specs send no user agent, so a spec that
  checks `Ahoy::Visit` passes against an empty list and proves nothing. Send a
  browser string —
  `get path, env: { "HTTP_USER_AGENT" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15" }` —
  and assert the exact list (`eq(["203.0.113.0"])`), not `all(...)`.

  Ahoy adds `track_ahoy_visit` and `set_ahoy_request_store` to every
  controller, `ActionController::API` included. A controller that only
  another program calls, such as an internal API, a webhook receiver or an
  uptime check, then logs `[ahoy] Visit excluded` at info on every call,
  because the caller has a bot's user agent or none. Skip both callbacks on
  any controller a browser never calls:

  ```ruby
  skip_before_action :track_ahoy_visit
  skip_around_action :set_ahoy_request_store
  ```

  Here the `/up/jobs` controller (`app/controllers/health/jobs_controller.rb`)
  and the `Internal::` controllers the gateway calls already do. ahoy_matey 5.5.0, checked 2026-11-23.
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
