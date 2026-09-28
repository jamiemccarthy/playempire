---
name: rails-testing
description: Run, write, and debug the four CI gates in this Rails 8 + FactoryBot + Capybara/Selenium app — RSpec (`rake rspec:claude`), RuboCop (`bin/rubocop`), Brakeman (`bin/brakeman`), and database_consistency (schema vs. models). Load when running any of those, writing model/request/system specs, debugging ordering-dependent failures, checking that a passing spec could actually have failed, using factories, hitting RSpec gotchas (`skip:` vs `skip`, `dom_id` in specs, transactional fixtures, `update_column` for test setup), hitting brakeman's `--ensure-latest` / "not the latest version" error, or when CI's `schema_consistency` job fails. For Turbo/Capybara-specific patterns (`js_click_button`, `robust_fill_in`, broadcast assertions, popover geometry), see also the `rails-turbo` skill.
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
bundle exec database_consistency          # report; exits non-zero on findings
```

**Run it after a batch of migrations or model changes, not on every commit.**
It has nothing new to say otherwise, and unlike the other three it needs a
migrated database to introspect — locally that's development, so run your
migrations first. CI runs it against the test database after `db:test:prepare`.

Findings are configured, not just fixed. `.database_consistency.yml` silences
the schemas this project doesn't own and four checkers that are opinionated
rather than defect-finding; a real finding you aren't fixing today goes in
`.database_consistency.todo.yml` via `-g` instead, which keeps the check live
for new code. The `rails-stack` skill's `references/gems.md` covers which
mechanism to use when.

### Not gates

`bundler-audit` and `importmap audit` run nightly, not on push — a finding
there is orthogonal to the diff and shouldn't block a build.

## Running specs: use `rake rspec:claude`, not bare `rspec`

```bash
bundle exec rake rspec:claude                            # full suite
bundle exec rake rspec:claude ARGS="spec/models/foo.rb"  # single file
bundle exec rake rspec:claude ARGS="--seed 1234"         # replay a specific seed
```

**Why:** bare `bundle exec rspec` discards the seed (needed to replay ordering failures) and runs SimpleCov (slow, rarely needed). The rake task:

- Always passes `--order random` so RSpec prints `Randomized with seed N` (config.order = :random alone doesn't print it)
- Sets `NO_COVERAGE=1` to skip SimpleCov (if you've configured it to honor that env var)
- Writes full output — backtraces, failure messages, everything — to `tmp/rspec_claude_runs/TIMESTAMP_seedN.txt`
- Emits one line on success: `GREEN  N examples, 0 failures  seed=XXXXX`
- On failure: summary + `rspec ./path:line` re-run lines + log path
- Purges log files older than 30 days; also deletes any Capybara screenshot PNGs referenced by deleted logs

The seed in the log filename makes it trivial to re-run: `ARGS="--seed XXXXX"`.

The task lives at `lib/tasks/rspec_claude.rake`. The flock guard lives at the top of `spec/spec_helper.rb`. For bisecting and the brakeman cooldown gotcha, see `references/troubleshooting.md`.

If you use SimpleCov, gate it on `unless ENV["NO_COVERAGE"]` so the rake task can skip it:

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

## Load when

| You're doing... | Read |
|---|---|
| Diagnosing a flaky / ordering-dependent failure (`--seed`, `--bisect`, isolation) | `references/ordering-and-flakes.md` |
| Writing FactoryBot factories or hitting collision/uniqueness errors | `references/factories.md` |
| Writing model or request specs and hit RSpec hooks/`skip:`/`dom_id` quirks | `references/rspec-patterns.md` |
| Testing code that calls an external API — VCR setup, deterministic ordering for `ORDER BY RANDOM()`, when to stub vs cassette | `references/external-apis.md` |
| Anything Capybara/Selenium/Turbo-related (`js_click_button`, `robust_fill_in`, broadcast assertions, geometry, dialog ESC) | `rails-turbo` skill, especially `references/system-specs.md` |
| Brakeman "not the latest version" error, or wanting to bisect through `rake rspec:claude` | `references/troubleshooting.md` |

## Quick-reference: when something doesn't work

| Symptom | Likely cause | Look in |
|---|---|---|
| Spec passes in isolation, fails in full suite | Test pollution (state leak) | `ordering-and-flakes.md` |
| `warning: already initialized constant NAME` in a run log, and a spec reads another file's data | Two spec files assign the same bare constant inside a `describe` block, so both land on `Object` | `ordering-and-flakes.md` |
| Same seed fails sometimes, passes others | Non-deterministic browser flake (not ordering) | `rails-turbo/system-specs.md` |
| `NameError: undefined local variable 'dom_id'` in a spec | `dom_id` is a view helper, not in RSpec example context | `rspec-patterns.md` |
| `skip "..."` inside `it` body runs `before` hooks first; hook fails | Use `it "...", skip: "reason"` parameter form | `rspec-patterns.md` |
| A spec fails because a feature isn't finished here; keep the suite green but be alerted when it's fixed | `pending` as the first body line (or `it "...", pending: "reason"` if a `before` hook can fail) | `rspec-patterns.md` |
| Can't `update!(state: :archived)` because state machine blocks it | Use `update_column` to bypass validations for test setup | `rspec-patterns.md` |
| Cross-state validator blocks a record you need in a specific state | `record.save!(validate: false)` | `rspec-patterns.md` |
| `email_address` factory collides when one example creates two users | Static value instead of `sequence(:email_address)` | `factories.md` |
| `<%# ... %>` comment renders literal `%>` on the page | Comment body contains `%>`; closes at first occurrence | `rails-turbo/views-and-forms.md` |
| `Notifications.subscribe` listener never fires in a spec | Used `publish` (skips timed block subscribers); use `instrument` | `rspec-patterns.md` |
| System spec 500s on an external call despite `rescue StandardError` | `WebMock::NetConnectNotAllowedError` inherits `Exception`; stub the service at its boundary | `external-apis.md` |
| Error-case `stub_request` ignored; happy-path `before` stub wins | Override stub less specific than the `before` stub; match the `with` constraint | `external-apis.md` |
| `bin/brakeman` errors "is not the latest version" | Latest brakeman released >7 days ago; cooldown gate has expired | `troubleshooting.md` |
| CI's `schema_consistency` job fails after a migration | Schema and model disagree — or a checker needs silencing | `rails-stack/gems.md` § database_consistency |
| `database_consistency` writes a crash report and exits 1 | Usually no database, or migrations behind | `rails-stack/gems.md` § database_consistency |

## Configuration baselines

- **Transactional fixtures**: `config.use_transactional_fixtures = true`. Since Rails 5.1 the test process pins one AR connection across test + Puma threads, so transactional fixtures work for system specs. DatabaseCleaner with truncation is slower per-test and unnecessary.
- **Random order**: `config.order = :random` in `spec_helper.rb` and (via the `--order random` CLI flag the rake task adds) the seed is printed and reproducible.
- **rack-attack**: when present, swap to `NullStore` per-example so throttle counters don't leak between examples — see `rails-turbo/system-specs.md`.

## Test types in this app

- **Unit / model specs** (`spec/models/`, `spec/lib/`) — no browser, no Capybara. Bare `fill_in`/`click_button` aren't relevant here. Use FactoryBot, transactional fixtures.
- **Request specs** (`spec/requests/`) — exercise controllers via `get`/`post`. No browser. Use these in preference to system specs when the assertion is "did the request do the right thing on the server" (returns 422, updates the DB, redirects).
- **System specs** (`spec/system/`) — full browser, Capybara → Selenium → headless Chrome. Required for assertions that depend on JS, Stimulus, Turbo Stream broadcasts, View Transitions. **Use `js_click_button`, `robust_fill_in`, `click_button_accepting_confirm` from `spec/support/system_click_helpers.rb` — never bare `click_button`/`fill_in`/`accept_confirm`.** See `rails-turbo/references/system-specs.md` for the full taxonomy.

Pick the lowest-level spec type that covers the assertion. A controller-side change with no JS dependency belongs in a request spec; reserve system specs for genuinely browser-driven behavior.
