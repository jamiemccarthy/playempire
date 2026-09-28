# RSpec patterns and gotchas

Patterns that aren't browser-specific (those live in `rails-turbo/references/system-specs.md`). These trip people up across model, request, and system specs alike.

## `skip:` parameter vs inline `skip` — hooks fire differently

`skip "reason"` called inside an `it` body is evaluated at runtime. By that point, RSpec has already run the `before` hooks for the example. In system specs, that means `sign_in_as` (and any other browser-touching setup) fires before the skip short-circuits the test body. If a `before` hook itself can fail (e.g. browser in a bad state from a prior example, or a flaky external dependency), the example is marked **failed** rather than pending.

`skip:` as a parameter on the `it` call is evaluated at load time. RSpec marks the example pending without running any hooks at all.

```ruby
# Bad — before { sign_in_as } fires, then raises if browser state is dirty.
# The skip never gets a chance.
it "does the thing" do
  skip "flaky in CI"
  ...
end

# Good — no hooks fire at all.
it "does the thing", skip: "flaky in CI" do
  ...
end
```

**Rule:** use the `skip:` parameter form for any example whose `before` hooks do work that can fail (browser interaction, external API calls, expensive setup). The inline form is only safe when the `before` block is side-effect-free pure-Ruby setup, OR when the skip condition depends on runtime info (e.g. an environment variable, a `defined?` check).

## `pending` for a test that is genuinely broken but will be fixed

When a spec fails because a feature is not finished in this environment (a page that renders nothing without a service or API stub that is not set up, a row of data that never appears), mark it `pending` rather than deleting it or shipping a red suite:

```ruby
it "shows the widget's price on the index" do
  pending "the index page needs widget data that is not loaded in this test environment"
  expect(page).to have_css(".widget-price", text: "$12.00")
end
```

`pending` as the first statement in the body runs the `before` hooks and the rest of the example, but treats any failure as pending instead of failed — so the suite goes green while the test still runs. The point over `skip`: if the underlying problem is later fixed and the body starts **passing**, RSpec reports the example as failed with a "FIXME" message instead of quietly green. That failure is the signal to remove the `pending` line. `skip` never does this, so `skip` is for cases that are expected to stay out indefinitely; `pending` is for "expected to be fixed, alert me when it is."

Two caveats:
- `pending` inside the body behaves like inline `skip`: `before` hooks already ran. If a `before` hook itself can fail, use `pending` with the reason as an `it` parameter form instead — `it "...", pending: "reason" do` — which is marked pending before any hook runs.
- Keep the reason specific enough to search on and to know what to remove: name the missing piece (the stub, the service, the migration, the data), not just "broken."

## `dom_id` is not available in RSpec example context

`dom_id(record)` is a Rails view helper mixed into `ActionView::RecordIdentifier`. It is not available directly in RSpec examples. Use a CSS text scope or the CSS id string:

```ruby
# Wrong — NameError
find("##{dom_id(widget)}")

# Right
find(".widget-card", text: widget.name)
# or, if the model follows the standard pattern
find("#widget_#{widget.id}")
```

If you genuinely need `dom_id` in many specs, `include ActionView::RecordIdentifier` in a support module loaded by `rails_helper.rb`. Generally not worth it for a handful of selectors.

## `update_column` to force state for test setup

If a state machine, `before_save`, or validation blocks direct assignment of a state you need for a test scenario, `update_column` bypasses callbacks and validations:

```ruby
widget = FactoryBot.create(:widget)
widget.update_column(:status, "archived")
```

This is acceptable for setting up test data that exercises a code path the state machine wouldn't otherwise let you reach. Don't use it in production code — bypassing validations there is almost always a bug.

## `save!(validate: false)` for invariant-violating test subjects

Similar to `update_column` but for the create path. When a test needs a record in a state that would normally be invalid (e.g. a record that violates a cross-model invariant, forced into a specific status to test the system's reaction), use `record.save!(validate: false)` rather than fighting the validators:

```ruby
widget = Widget.new(name: "Impossible", status: :active, weight: -1)
widget.save!(validate: false)
```

Document why the invariant is bypassed — "we're testing X's reaction to the impossible state, not whether the invariant fires" — so a future reader doesn't conclude the invariant should be loosened.

## `after_commit` doesn't fire with `use_transactional_fixtures: true`

RSpec wraps each example in a database transaction that's rolled back at the end (`config.use_transactional_fixtures = true` in `rails_helper.rb`). `after_commit` callbacks fire only when a transaction actually commits — which never happens inside an example. So any callback registered with `after_commit` is silently skipped in model/request specs; `after_save` still fires.

```ruby
after_commit :enqueue_background_job  # will NOT run in specs
after_save   :enqueue_background_job  # WILL run
```

Don't rewrite production callbacks to `after_save` just to make a test pass — `after_commit` is usually the correct production choice (e.g. so a mailer worker can read the committed record). Instead, test the observable outcome rather than the callback firing. For an enqueued job, assert on the ActiveJob queue, which is independent of which callback enqueues it:

```ruby
it "enqueues the job when saved" do
  expect { record.save! }.to have_enqueued_job(MyJob)
end
```

Note that Solid Queue / ActiveJob is itself transactional in test mode — a job insert is rolled back with the surrounding transaction. Use `have_enqueued_job` (asserts the enqueue was attempted) or `perform_enqueued_jobs` (actually runs it) rather than expecting a row to persist in the queue table.

## Testing ActiveJob: block-form matcher, and `perform` vs `perform_now`

**Prefer the block form `expect { … }.to have_enqueued_job`, not the non-block `have_been_enqueued`.** The non-block matcher counts *all* jobs enqueued since the test adapter was last cleared, so it accumulates across examples unless you `clear_enqueued_jobs` between them — producing baffling "expected 1 job, enqueued 8" failures where the extras leaked from earlier examples. The block form scopes to what was enqueued inside the block and needs no clearing. Chain with `.and`:

```ruby
# good — scoped to the block, no cross-example leakage
travel_to(some_time) do
  expect { described_class.new.perform }
    .to have_enqueued_job(MyJob).with("a")
    .and have_enqueued_job(MyJob).with("b")
end

# avoid unless you clear_enqueued_jobs in a before hook
expect(MyJob).to have_been_enqueued.with("a")
```

**To assert a job *raises*, call the bare `described_class.new.perform(...)`, not `perform_now`.** `retry_on` / `discard_on` are wired into ActiveJob's execution wrapper (`perform_now`), so under `perform_now` a raised error is caught and swallowed into a retry/discard instead of propagating — an `expect { … }.to raise_error(...)` won't see it. Calling the bare `perform` instance method runs the job body without that wrapper, so exceptions surface and you can assert a guard's side-effect-free abort (nothing written, nothing enqueued):

```ruby
# WRONG for a retry_on'd job — the error is swallowed into an async retry, never raised
expect { MyJob.perform_now(bad_input) }.to raise_error(MyError)

# RIGHT — runs the body below the retry layer, so the raise propagates
expect { MyJob.new.perform(bad_input) }.to raise_error(MyError)
```

## Testing `ActiveSupport::Notifications` subscribers: `instrument`, not `publish`

A subscriber registered with the block form — `ActiveSupport::Notifications.subscribe("name") { |*args| ... }`, the usual initializer pattern for email-delivery logging, audit hooks, metrics — is a *timed* subscriber. `ActiveSupport::Notifications.publish` only invokes *evented* subscribers, so it silently skips the block subscriber: no side effect, and the spec fails with a confusing "changed by 0" (or a wrong assertion passes).

```ruby
# WRONG — timed block subscriber never fires
ActiveSupport::Notifications.publish("deliver.action_mailer", payload)

# CORRECT — fires synchronously, runs all matching subscribers inline before returning
ActiveSupport::Notifications.instrument("deliver.action_mailer", payload)
```

`instrument` without a block runs the notification (start → finish) immediately, which is what drives timed subscribers. Use it for any spec exercising an initializer-registered `subscribe` callback.

## Partial stubs: `and_call_original` before the specific `.with(...)` override

When you partial-stub a method called with several argument sets — a real fallback for most, a canned return for one — order matters. Each `allow(obj).to receive(:m)` **resets** the message's stubs, so a blanket stub set *last* wipes a specific `.with(...)` override above it:

```ruby
# WRONG — the blanket and_call_original (set last) wipes the .with(FLAG) stub
allow(Flipper).to receive(:enabled?).with(MyFlag::KEY).and_return(true)
allow(Flipper).to receive(:enabled?).and_call_original
# → every call, including .with(MyFlag::KEY), runs the real method → flag reads false

# RIGHT — general fallback first, then the specific override
allow(Flipper).to receive(:enabled?).and_call_original
allow(Flipper).to receive(:enabled?).with(MyFlag::KEY).and_return(true)
```

This bites hardest in request specs: the symptom isn't "stub didn't work" — the real method runs, so a feature-flagged path falls through to its real dependency (a live S3/R2 fetch), surfacing as a confusing `WebMock::NetConnectNotAllowedError` from deep inside rather than a flag assertion failure. **Rule:** when combining a blanket default (`and_call_original` or any argument-less stub) with `.with(args)` overrides on the same message, set the blanket one **first**.

## Sentry alerts: static message for grouping, variable detail in `extra`

Sentry groups issues by the **message string**, so interpolating variable detail into the message (`"X stale: feed=ed_visits age=25d"`) makes every distinct value its own issue — one spreading problem fragments into dozens of alerts. Production code should use a static message plus `extra:` (see the deploy-and-verify skill's Sentry gotcha). In specs, that means asserting on `extra`, **not** a message regex — `hash_including` nests cleanly:

```ruby
expect(Sentry).to have_received(:capture_message).with(
  "Contagion source-data stale",
  hash_including(level: :error, extra: hash_including(
    stale: array_including(hash_including(feed: "hospital_admissions")))))
```

A message-regex assertion (`.with(/hospital_admissions/, ...)`) silently mismatches once the detail moves to `extra`, and "received with unexpected arguments" won't point at the grouping decision — leave a one-line spec comment noting *why* the message is static.

## `let` vs `let!` ordering

`let` is lazy: the block runs the first time the name is referenced in the example. `let!` is eager: it runs as a `before` hook, in the order the `let!` declarations appear in the file. This matters when test data must exist before another `before` block runs:

```ruby
let!(:widget_a) { FactoryBot.create(:widget, featured: true) }
let!(:widget_b) { FactoryBot.create(:widget, featured: true) }

before do
  # By the time this runs, widget_a and widget_b already exist.
  Widget.where(featured: true).where.not(id: [widget_a.id, widget_b.id]).update_all(featured: false)
end
```

If the `before` block declared *before* the `let!` declarations referenced `widget_a`, it'd run first and `widget_a` wouldn't exist yet — NameError or nil.

## Test the public surface, not the implementation

Avoid asserting on private methods, instance variables, or internal class-attribute state. If the test breaks every time you refactor the implementation without changing behavior, it's coupled to implementation rather than behavior. Drive the spec from a public entry point (a controller action, a service `.call`, a model save) and assert on observable outcomes (DB state changes, returned values, side effects you can detect from the outside like emails sent, broadcasts fired, files written).

## ERB `<%# %>` comments — first `%>` wins

Not strictly an RSpec concern but it bites view specs and partials: `<%# comment %>` ends at the **first** `%>` encountered, even inside a usage example in the comment body:

```erb
<%# Usage:
      <%= render "...",
            display_attr: :name %>   ← comment closes HERE, not at the next line
%>                                   ← literal `%>` rendered on the page
```

**Fix:** remove `%>` from usage examples inside `<%# %>` comments, truncate before the closing tag, or use `# ` Ruby-comment style in the example.

## Toggling production-only `config.x.*` flags in specs

Production-only features (e.g. `enable_recaptcha`, future force-SSL) should be gated on `Rails.application.config.x.<flag> == true`, not on `Rails.env.production?` — this lets specs flip the flag without faking the environment. To exercise the production path from a single example:

```ruby
around do |ex|
  Rails.application.config.x.enable_recaptcha = true
  ex.run
ensure
  Rails.application.config.x.enable_recaptcha = nil
end
```

**Rails 8 footgun:** an *unset* `config.x.foo` returns an empty `ActiveSupport::OrderedOptions`, which is **truthy**. A bare `if config.x.foo` always proceeds. Always compare with `== true` literally — both at the read site and in any guard the spec sets up.

## `freeze_time` / `travel_to` for time-sensitive assertions

```ruby
require "active_support/testing/time_helpers"

RSpec.describe Post do
  include ActiveSupport::Testing::TimeHelpers

  it "uses now" do
    freeze_time
    post = FactoryBot.create(:post)
    expect(post.created_at).to eq(Time.current)
  end
end
```

`freeze_time` freezes at `Time.current` for the example; `travel_to(specific_time)` sets the clock to a specific moment. Both auto-unfreeze at the end of the example (no explicit `travel_back` needed if you `include` the module).

Don't write `expect(post.created_at).to be_within(1.second).of(Time.current)` as a workaround for not freezing time — `freeze_time` is the right tool. The `be_within` form hides off-by-something bugs.
