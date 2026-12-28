---
name: rails-testing
description: Run, write, and debug the four CI gates in this Rails 8 + FactoryBot + Capybara/Selenium app — RSpec (`rake rspec:claude`), RuboCop (`bin/rubocop`), Brakeman (`bin/brakeman`), and database_consistency (schema vs. models). Load when running any of those, writing model/request/system specs, debugging ordering-dependent failures, checking that a passing spec could actually have failed, a slow suite, deleting or trimming specs, using factories, hitting RSpec gotchas (`skip:` vs `skip`, `pending` for known-broken specs, a `let` named `post`, `dom_id` in specs, transactional fixtures, `update_column` for test setup), hitting brakeman's `--ensure-latest` / "not the latest version" error, or when CI's `schema_consistency` job fails. For Turbo/Capybara-specific patterns (the Chrome driver setup, clicks or typing silently ignored, broadcast assertions, popover geometry), see also the `rails-turbo` skill.
---

# Rails testing

## The CI gates

CI runs four jobs on every push. Three are cheap and belong in your pre-commit
routine; the fourth is triggered by schema changes rather than by every commit.

### The three to run before committing

At every break where work is ready to commit:

```bash
bundle exec rake rspec:claude    # specs
bin/rubocop                      # lint (-a to autocorrect)
bin/brakeman                     # security scan
```

Brakeman is not optional even on pure-Ruby or pure-view changes — it catches HTTP Verb Confusion, redirect-from-params accidents, and mass-assignment regressions. Treat any warning above informational as a failing build.

For HTTP Verb Confusion specifically, the fix is usually to check `request.head?` alongside `request.get?` — Brakeman flags the narrower form, because a HEAD request reaches a branch written to assume GET.

### The fourth: database_consistency

CI's `schema_consistency` job checks that the Postgres schema and the Active
Record models still agree — a `validates :email, uniqueness: true` with no
unique index, a `validates presence` on a nullable column, a foreign key whose
type doesn't match the key it points at.

```bash
bundle exec database_consistency -c .database_consistency.todo.yml                 # against development
RAILS_ENV=test bundle exec database_consistency -c .database_consistency.todo.yml  # exactly what CI runs
```

Both exit non-zero on findings. `-c` adds the todo file to the
`.database_consistency.yml` the gem always loads, and that is what keeps the
findings parked there quiet. Without it they all come back and the run fails
while CI is green, which reads like a regression in whatever you just migrated.

**Run it after a batch of migrations or model changes, not on every commit.**
It has nothing new to say otherwise, and unlike the other three it needs a
migrated database to introspect — locally that's development, so run your
migrations first. CI runs it against the test database after `db:test:prepare`,
and so does `bin/ci` (`config/ci.rb`), after the RSpec and seeds steps have
prepared that database.

Findings are configured, not just fixed. `.database_consistency.yml` silences
the schemas this project doesn't own and four checkers that are opinionated
rather than defect-finding; a real finding you aren't fixing today goes in
`.database_consistency.todo.yml` via `-g` instead, which keeps the check live
for new code. The `rails-stack` skill's `references/gems.md` covers which
mechanism to use when.

### CI runs its checks in `RAILS_ENV=test`

The one exception is the `lint` job's `zeitwerk:check`, which runs in
development. It only loads every class to check file and constant names, so the
differences below don't affect it. Don't move any other check there.

When a check fails in test and passes in development, moving the CI job to
development looks like the tidy fix. It is not: it trades a visible failure for
an invisible one, because the job then goes green while testing a configuration
the app never runs in.

Development differs in ways that change what a check sees:

- **Eager loading is off**, so anything walking `Rails.application.eager_load!`
  or reasoning about the full model set sees a different world.
- **`dotenv` loads `.env`**, which CI does not have — so a laptop run reads
  credentials and settings the CI run cannot.
- **Caching, `letter_opener`, Bullet and `better_errors`** are in the
  development middleware stack and not the test one.
- **The database holds your working data**, not a schema-loaded fixture. A
  check that introspects rows rather than schema gets a different answer per
  machine.
- **Prepared statements are off**, because `query_log_tags_enabled = true` in
  `development.rb` turns them off (Rails 8.1.4.1). A `?` in raw SQL becomes the
  value itself. In test and production Postgres gets the value separately and
  has to work out its type, which it can't in date arithmetic:
  `where("due_on >= week_end + ?", 42)` works in the development console and
  raises `PG::AmbiguousFunction` in a spec. Cast the value:
  `week_end + ?::integer`.

So a green development run is not evidence about CI. **If a check passes only
in development, that difference is the finding — chase it rather than adopting
it.**

This is about the environment a *CI job* runs in, not about where you may point
a tool by hand. Running `database_consistency` against the
development database while iterating on migrations is normal and fine.

### Not gates

`bundler-audit` and `importmap audit` run nightly, not on push — a finding
there is orthogonal to the diff and shouldn't block a build.

## Running specs: use `rake rspec:claude`, not bare `rspec`

```bash
bundle exec rake rspec:claude                            # full suite
bundle exec rake rspec:claude ARGS="spec/models/foo.rb"  # single file
bundle exec rake rspec:claude ARGS="--seed 1234"         # replay a specific seed
bundle exec rake rspec:claude ARGS="spec/models/foo.rb:42"              # one example, by line
bundle exec rake rspec:claude ARGS="spec/models/foo.rb -e 'does a thing'"  # examples by name
```

**Why:** bare `bundle exec rspec` discards the seed (needed to replay ordering failures) and runs SimpleCov (slow, rarely needed). The rake task:

- Splits `ARGS` the way a shell does (`Shellwords.split`), so a quoted argument like `-e 'does a thing'` reaches RSpec whole
- Always passes `--order random` so RSpec prints `Randomized with seed N` (config.order = :random alone doesn't print it)
- Sets `NO_COVERAGE=1` to skip SimpleCov (if you've configured it to honor that env var)
- Writes full output — backtraces, failure messages, everything — to `tmp/rspec_claude_runs/TIMESTAMP_seedN.txt`
- Emits one line on success: `GREEN  N examples, 0 failures  in 1 minute 21 seconds  seed=XXXXX`, and a `SLOWER` line when a full run took much longer than the last one
- Passes `--profile 10`, so every log lists its slowest examples
- On failure: summary + `rspec ./path:line` re-run lines + log path
- Purges log files older than 30 days; also deletes any Capybara screenshot PNGs referenced by deleted logs
- Runs `bin/rails dartsass:build` first when a stylesheet is newer than `app/assets/builds/` (or nothing is built yet), printing one `CSS    rebuilt` line. System specs load the built CSS as it is on disk, and bare RSpec never rebuilds it (dartsass-rails hooks the build onto `test:prepare`, which RSpec doesn't run). So a bare `rspec` run without `bin/dev`'s watcher can fail a layout spec, or pass one, against CSS that no longer matches the SCSS.

The seed in the log filename makes it trivial to re-run: `ARGS="--seed XXXXX"`.

The task lives at `lib/tasks/rspec_claude.rake`. The flock guard lives at the top of `spec/spec_helper.rb`. For bisecting and the brakeman cooldown gotcha, see `references/troubleshooting.md`.

SimpleCov starts only `unless ENV["NO_COVERAGE"]`, so the rake task can skip it:

```ruby
# spec/rails_helper.rb (top)
require "simplecov"
SimpleCov.start("rails") { minimum_coverage 0 } unless ENV["NO_COVERAGE"]
```

**The threshold starts at 0 and is meant to move.** A fresh fork has almost no
project code of its own, so any non-zero value fails the suite on day one —
but 0 also means the check is doing nothing, and it will go on doing nothing
for as long as nobody revisits it. Raise it to 40 once there are a handful of
models and controllers, and to 80–90 once the app is real.

While the threshold is 0, CI's two RSpec steps set `NO_COVERAGE: "1"`, because
nothing reads the measurement: it cost 72 seconds against 64 for one suite
(2026-12-10). Remove that when raising the threshold.

## Use the smallest input that can make the assertion fail

For a threshold of 10, create 12 rows, not 99. For a file loader, use the header
and a few real rows. Specs that take the real constant or the real data file,
because it was the easiest thing to reach for, are what make a suite slow. When
the suite is slow already, or before deleting a spec as redundant, read
`references/keeping-specs-fast.md`.

## A spec that has only ever passed has proved nothing yet

A first green run is ambiguous. It is equally consistent with "the code is
right" and with "this assertion could not have failed." That ambiguity matters
most where the assertion is that something is **equal**, **unchanged**, or
**identical**, because those go quiet rather than red when the thing they
compare turns out to be empty or never to have run.

RSpec will not warn you. Both of these pass:

```ruby
expect([]).to all(be_invalid_in_every_way)  # no such predicate; all() never calls it
expect { }.not_to change { counter }        # the block does nothing
```

So for a guard of that kind, spend the ninety seconds:

1. Break the source in the smallest way the spec claims to catch.
2. Run it. Check that it goes red, and that the examples that fail are the ones
   you expected — not fewer, not different ones.
3. Put the source back. Copy the file aside first and copy it back, so undoing
   it is mechanical rather than an edit you have to remember:

```bash
cp app/models/thing.rb tmp/thing.rb.bak
# break it, run the spec, then:
cp tmp/thing.rb.bak app/models/thing.rb
```

Don't undo the break with `git checkout -- <file>`: it also throws away any
uncommitted work in that file.

Two shapes that pass while testing nothing:

- **An equality over data that isn't there.** A spec asserts that two code
  paths produce the same output across several cases, and passes — exactly as
  it would if the fixture held no data for those cases at all. It needs a
  companion example asserting the fixture really does exercise each case, and a
  deliberate break proving the equality can fail.
- **A change you cannot attribute.** A spec moves two settings at once and
  asserts the output changed. Passing shows that *at least one* of them reached
  the output; a setting that is silently inert still looks tested. Add a second
  example that moves only the other setting.

The general practice is called mutation testing. This is the hand-run version,
worth doing for the few specs whose failure mode is silence. Checked against
RSpec 3.13 in 2026-08.

## Don't drive the test environment with `bin/rails runner`

To try out application code that is meant to run under test, write or edit a
spec and run it the normal way. `bin/rails runner` and `rails console` are
development and production tools, and exercising app code through one under
`RAILS_ENV=test` misleads you quietly.

Two reasons, either one enough:

- **Writes escape the rollback.** A row created by a runner lands outside any
  example's transaction, so `use_transactional_fixtures` never removes it. It
  stays in the test database, and the next count or uniqueness assertion that
  touches that table fails — against data no spec created. That reads like a
  regression in whatever you just wrote, and the search starts in the wrong
  place.
- **You are not observing what a spec observes.** The runner boots the app
  without any of RSpec's configuration: no `rails_helper`, no `before` hooks,
  no stubs, no factory setup, none of the per-example state a spec relies on.
  Code that behaves one way there can behave another way in an example, so
  what you learn does not transfer.

A spec file costs about the same to write, runs under the real conditions, and
you can keep it or throw it away afterwards.

If rows are already in the test database, rebuild it from schema:

```bash
bin/rails db:test:prepare
```

Asking the test environment about its own configuration is a different thing,
and a reasonable use of the runner — `RAILS_ENV=test bin/rails runner 'p
SemanticLogger.appenders.size'` answers a question no spec can, because a spec
runs inside RSpec's setup rather than a plain boot. Neither reason above
applies: it writes nothing, and what it observes *is* the boot. The advice is
about exercising application code, not about inspecting how the environment
starts up.

## Load when

| You're doing... | Read |
|---|---|
| Diagnosing a flaky / ordering-dependent failure (`--seed`, `--bisect`, isolation) | `references/ordering-and-flakes.md` |
| Writing FactoryBot factories or hitting collision/uniqueness errors | `references/factories.md` |
| Writing model or request specs and hit RSpec hooks/`skip:`/`pending`/`let`/`dom_id` quirks | `references/rspec-patterns.md` |
| Testing code that calls an external API — VCR setup, deterministic ordering for `ORDER BY RANDOM()`, when to stub vs cassette | `references/external-apis.md` |
| Testing code that calls `EmpireGateway` (this project only): replies recorded from a real game with `EmpireReplies` | `empire-server` skill, `references/testing-with-recorded-replies.md` |
| Anything Capybara/Selenium/Turbo-related (the Chrome driver setup, clicks or typing silently ignored, broadcast assertions, geometry, dialog Escape) | `rails-turbo` skill, especially `references/system-specs.md` |
| The suite is slow, or you're deleting or trimming specs | `references/keeping-specs-fast.md` |
| Brakeman "not the latest version" error, wanting to bisect through `rake rspec:claude`, or a failing system spec's screenshot | `references/troubleshooting.md` |

## Quick-reference: when something doesn't work

| Symptom | Likely cause | Look in |
|---|---|---|
| Spec passes in isolation, fails in full suite | Test pollution (state leak) | `ordering-and-flakes.md` |
| Fails only after the full set of earlier specs; every half or slice of them passes; bisect doesn't converge | Something that grows with every spec run (a FactoryBot sequence, ids, the clock), not one spec affecting another | `ordering-and-flakes.md` step 3 |
| A system spec's click, `fill_in` or keypress silently does nothing, in one example per run | Chrome's breached-password dialog after signing in with common credentials; the driver must turn off `password_manager_leak_detection` | `rails-turbo/system-specs.md` |
| A click or fill inside a frame that loads from `src` does nothing, now and then, more often in CI or the full suite | The spec acted before `turbo:frame-load` ran, and a handler for it undid the action; wait for `turbo-frame#id[complete]` | `rails-turbo/system-specs.md` § Sync points |
| A rate-limit or throttle spec fails now and then in CI, getting the un-throttled response | The burst straddled a window boundary, splitting the count; pin the clock with `travel_to` in an `around` | `rspec-patterns.md` § freeze_time / travel_to |
| After interrupting a run with system specs, your own Chrome won't open (macOS) | A headless test Chrome survived the interrupt | `rails-stack` skill, `local-dev-troubleshooting.md` |
| `warning: already initialized constant NAME` in a run log, and a spec reads another file's data | Two spec files assign the same bare constant inside a `describe` block, so both land on `Object` | `ordering-and-flakes.md` |
| Same seed fails sometimes, passes others | Non-deterministic browser flake (not ordering) | `rails-turbo/system-specs.md` |
| `NameError: undefined local variable 'dom_id'` in a spec | `dom_id` is a view helper, not in RSpec example context | `rspec-patterns.md` |
| `skip "..."` inside `it` body runs `before` hooks first; hook fails | Use `it "...", skip: "reason"` parameter form | `rspec-patterns.md` |
| A spec fails for a known outside reason; keep the suite green but find out when it's fixed | `pending "reason"` as the first line (or `it "...", pending:` if a `before` hook is what fails). Confirm the cause first | `rspec-patterns.md` § `pending` |
| A spec fails with `FIXED` / `Expected pending '...' to fail` | The pending reason has gone away; delete the `pending` line | `rspec-patterns.md` § `pending` |
| `ArgumentError: wrong number of arguments (given 2, expected 0)` on a `post` / `get` line in a request spec | A `let` of the same name replaces the request helper | `rspec-patterns.md` § HTTP verb |
| `Unable to find visible css "h4" with text "Foo"`, but the element is plainly in `page.html` | CSS `text-transform`; Capybara matches rendered text. Use `text: /foo/i` | `rails-turbo/system-specs.md` |
| A system spec failed and the log names a `[Screenshot Image]` PNG | Read it only as an image-capable Anthropic model; otherwise dump `page.html` | `troubleshooting.md` |
| `wrong number of arguments` from `expect(x).to match(...)`, `include(...)` or `eq(...)` | A helper method in the spec has the matcher's name | `rspec-patterns.md` § matcher |
| `PG::AmbiguousFunction: operator is not unique: date + unknown`, from a query that works in the development console | A `?` in date arithmetic needs a cast, `?::integer`; development hides this because its prepared statements are off | § "CI runs its checks in `RAILS_ENV=test`" above |
| Can't `update!(state: :archived)` because state machine blocks it | Use `update_column` to bypass validations for test setup | `rspec-patterns.md` |
| Cross-state validator blocks a record you need in a specific state | `record.save!(validate: false)` | `rspec-patterns.md` |
| `email_address` factory collides when one example creates two users | Static value instead of `sequence(:email_address)` | `factories.md` |
| `<%# ... %>` comment renders literal `%>` on the page | Comment body contains `%>`; closes at first occurrence | `rails-turbo/views-and-forms.md` |
| `Notifications.subscribe` listener never fires in a spec | Used `publish` (skips timed block subscribers); use `instrument` | `rspec-patterns.md` |
| System spec 500s on an external call despite `rescue StandardError` | `WebMock::NetConnectNotAllowedError` inherits `Exception`; stub the service at its boundary | `external-apis.md` |
| Error-case `stub_request` ignored; happy-path `before` stub wins | Override stub less specific than the `before` stub; match the `with` constraint | `external-apis.md` |
| A count or uniqueness assertion fails against rows no spec created | Something wrote to the test database outside an example — usually `bin/rails runner` or a console pointed at it. `bin/rails db:test:prepare` | § "Don't drive the test environment with `bin/rails runner`" above |
| `bin/brakeman` errors "is not the latest version" | Latest brakeman released >7 days ago; cooldown gate has expired | `troubleshooting.md` |
| CI's `schema_consistency` job fails after a migration | Schema and model disagree — or a checker needs silencing | `rails-stack/gems.md` § database_consistency |
| `database_consistency` writes a crash report and exits 1 | Usually no database, or migrations behind | `rails-stack/gems.md` § database_consistency |
| `schema_consistency` fails in CI but passes locally, naming models whose index exists | A gem rewriting SQL in the test env (e.g. appending `ORDER BY RANDOM()`) lands inside the captured predicate | `rails-stack/gems.md` § database_consistency |
| `schema_consistency` still reports a missing unique index after you added one | Conditional validator: needs an explicit `conditions:`, and the index `where:` spelled with `::text` casts | `rails-stack/gems.md` § database_consistency |

## Configuration baselines

- **Transactional fixtures**: `config.use_transactional_fixtures = true`. Since Rails 5.1 the test process pins one AR connection across test + Puma threads, so transactional fixtures work for system specs. DatabaseCleaner with truncation is slower per-test and unnecessary.
- **Random order**: `config.order = :random` in `spec_helper.rb` and (via the `--order random` CLI flag the rake task adds) the seed is printed and reproducible.
- **rack-attack**: when present, swap to `NullStore` per-example so throttle counters don't leak between examples — see `rails-turbo/system-specs.md`.

## Test types in this app

- **Unit / model specs** (`spec/models/`, `spec/lib/`) — no browser, no Capybara. Bare `fill_in`/`click_button` aren't relevant here. Use FactoryBot, transactional fixtures.
- **Request specs** (`spec/requests/`) — exercise controllers via `get`/`post`. No browser. Use these in preference to system specs when the assertion is "did the request do the right thing on the server" (returns 422, updates the DB, redirects).
- **System specs** (`spec/system/`) — full browser, Capybara → Selenium → headless Chrome. Required for assertions that depend on JS, Stimulus, Turbo Stream broadcasts, View Transitions. Use Capybara's own `click_button`, `click_link` and `fill_in`; the Chrome driver must turn off `password_manager_leak_detection`, or input silently drops after a sign-in. Turbo confirms work with Capybara's `accept_confirm` / `dismiss_confirm` around a real click. See `rails-turbo/references/system-specs.md`.

Pick the lowest-level spec type that covers the assertion. A controller-side change with no JS dependency belongs in a request spec; reserve system specs for genuinely browser-driven behavior.
