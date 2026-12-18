# Turbo broadcasts and streams

Server-to-browser DOM mutation: `turbo_stream.*` from controllers, `broadcast_*_to` from models. The trap surface here is mostly about (a) what helpers are and aren't available outside views, (b) avoiding double-mutation when both a controller response and a model callback want to touch the same row, and (c) the silent failure modes that put broadcasts into the void.

## `turbo_stream.remove` in controllers: pass the model, not `dom_id`

`dom_id` is an ActionView helper. It's available in views and (via `include ActionView::RecordIdentifier`) in models, but **not** in controllers by default. Calling `dom_id(@comment)` inside a controller action raises `NoMethodError`.

`turbo_stream.remove` (and other `turbo_stream.*` helpers) accept a model instance directly — turbo-rails calls `dom_id` internally:

```ruby
# Wrong — NoMethodError: undefined method 'dom_id' for an instance of Posts::CommentsController
format.turbo_stream { render turbo_stream: turbo_stream.remove(dom_id(@comment)) }

# Right — turbo_stream.remove calls dom_id on the model itself
format.turbo_stream { render turbo_stream: turbo_stream.remove(@comment) }
```

The same applies to `turbo_stream.replace`, `turbo_stream.update`, etc. — pass the model wherever the helper accepts a "target". If you need the raw ID string for some reason, use `ActionView::RecordIdentifier.dom_id(@comment)`.

## `dom_id` in models

`dom_id` is not available in models by default. If a model callback calls `dom_id(self)` (e.g. to target a Turbo broadcast), include the helper:

```ruby
class Comment < ApplicationRecord
  include ActionView::RecordIdentifier

  after_update_commit :broadcast_row_replace, if: :saved_change_to_status?

  private

  def broadcast_row_replace
    broadcast_replace_to(
      [post, :comments],
      target: dom_id(self),
      partial: "posts/comments/comment_row",
      locals: { comment: self, post: post }
    )
  end
end
```

Without the `include`, you get `NoMethodError: undefined method 'dom_id'` at callback time.

## Broadcasts render with no request context — controller/view helpers fall back to defaults

`broadcast_replace_to` (and friends) render the partial inside the model callback or background job, not inside a controller action. There is no `request`, no `current_user`, no `params`, and no `helper_method`-exposed controller state. View helpers that depend on any of these silently return their empty/default value rather than raising — so the initial server-rendered partial looks correct and the Action Cable swap looks subtly wrong (missing badges, missing user-scoped UI, etc.).

Fix: pass whatever the partial needs as an explicit `locals:` and make the partial accept it as a local rather than reading it from a helper.

```ruby
broadcast_replace_to(
  [post, :comments],
  target: dom_id(self),
  partial: "posts/comments/comment_row",
  locals: { comment: self, post: post, flair: Posts::CommentsController::FLAIR_FOR }
)
```

## Single-source-of-truth: broadcasts own the row, controller HTTP response owns the modal/frame

When a record is editable via both a Turbo Frame modal (`<turbo-frame>` inside a `<dialog>`) and standalone pages, two pathways can mutate the same DOM element: the controller's HTTP response (`turbo_stream.replace dom_id(@record)`), and the model's `after_*_commit` broadcast (`broadcast_replace_to`). If both touch the row, every save produces two near-simultaneous mutations — one via HTTP response, one via WebSocket — racing each other. The frontend can't tell which mutation it's reacting to when deciding follow-up actions (e.g. measuring the row's location for a close-morph animation). Cross-section moves get especially confused because the broadcast does `remove + prepend` while the controller does a same-position replace.

**Rule of thumb:** broadcasts are the *single source of truth* for row-level DOM mutations. The HTTP response of the modal's submit handler does one thing only: clear the frame to signal "the form submission succeeded, close the modal." Don't have the controller also replace the row.

```ruby
# Controller — modal submit handler
def update
  if @record.update(record_params)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.update("record_modal_frame", "") }
      format.html         { redirect_to ... }  # standalone edit page
    end
  end
end

# Model — broadcasts own the row exclusively
after_update_commit :broadcast_row_replace  # NOTE: no if: :saved_change_to_<col>? guard.
                                            # Non-state edits still need to re-render the row.

def broadcast_row_replace
  # Decide replace-in-place vs. remove+prepend based on whether the
  # state change crosses index sections (see "cross-section moves" below).
end
```

Why drop the `if: :saved_change_to_<column>?` guard: with the controller no longer touching the row, a non-state edit (e.g. changing the body text on a published record, state unchanged) would otherwise leave the old row HTML on the page forever. The callback must fire on every update; the *method's* internal logic decides whether to replace, or remove-and-prepend, or no-op.

## Timing heuristics: broadcasts arrive after the HTTP response

A modal save triggers two near-simultaneous server-to-browser pathways:

1. **HTTP response** (sync from the user's perspective): the controller renders its `turbo_stream` response and the browser applies it. Fires `turbo:submit-end` when done.
2. **ActionCable broadcast** (async via WebSocket): the model `after_*_commit` callback fires, queues a payload to the cable channel, ActionCable serves it back to the browser.

These run on independent timelines. Both originate from the same `update` action's commit, but they take different paths and arrive in different orders. On a fast local connection, broadcasts typically arrive 5–30ms after the HTTP response. On a slow connection they can lag arbitrarily.

JS that depends on a broadcast having arrived (e.g. measuring the row's new location to morph the modal into it) must therefore **wait** for the broadcast. Three practical patterns:

- **Heuristic delay** — `setTimeout(() => doThing(), 80)` between `turbo:submit-end` and the broadcast-dependent action. Simple, works on fast connections, degrades to fallback path on slow ones. One app settled on this for the modal close-morph (80ms). The same 80ms heuristic appears in `stimulus-and-popovers.md`.
- **MutationObserver wait** — watch for the specific DOM mutation the broadcast will produce, run the action when it arrives, with a timeout fallback. More code, robust to network variance.
- **Server-coordinated signal** — server sends both the response and the broadcast, browser explicitly correlates them. Most plumbing; rarely worth it at this scale.

Similar timing-defer patterns occur elsewhere where browser-internal async work needs to settle before JS reads state — see `stimulus-and-popovers.md` for the `requestAnimationFrame` pattern after `<dialog>.close()` and after `.focus()`.

If you find yourself stacking three or more of these deferrals, that's a smell: refactor toward MutationObservers or explicit completion signals instead of stacking gambles.

## `broadcast_replace_to` swaps in place — it does not move the element across DOM sections

`broadcast_replace_to` finds the element at `target: dom_id(self)` and swaps its outer HTML for the new partial render. The element stays exactly where it is in the DOM tree. That's correct when the destination section is the same as the source — but if the record's state change should move the row from a `Drafts` section to a `Published` section (or any cross-section move keyed off state), a plain `replace` leaves the row visually stuck in the old section with the new state's content rendered onto it. The user sees a published-styled card sitting under the "Drafts" heading.

For cross-section moves, you need **two** broadcasts: `broadcast_remove_to` from the old location, then `broadcast_prepend_to` (or `append_to`) into the new section's container. Decide by comparing old vs. new state via `saved_change_to_<column>`:

```ruby
def broadcast_row_replace
  if saved_change_to_status?
    old_state, new_state = saved_change_to_status
    if section_for(old_state) != section_for(new_state)
      broadcast_remove_to([post, :comments], target: dom_id(self))
      broadcast_prepend_to(
        [post, :comments],
        target: "comments_section_#{section_for(new_state)}",
        partial: "posts/comments/comment_row",
        locals: { comment: self, post: post }
      )
      return
    end
  end
  broadcast_replace_to([post, :comments], target: dom_id(self), partial: "posts/comments/comment_row", locals: { comment: self, post: post })
end
```

Knock-on: tests that asserted `broadcasts(...).count == 1` may now see 2 broadcast frames per cross-section transition. Relax such assertions to `at_least(:once)` rather than tightening the model to a single broadcast that can't both move and re-render.

## `after_create_commit` + `after_update_commit` with the same filter name silently loses one

Rails's `CallbackChain` deduplicates registered callbacks by **filter name** (the symbol/method being called), not by event. So this looks fine but isn't:

```ruby
# Wrong — only the second registration survives
after_create_commit :broadcast_processing_indicator
after_update_commit :broadcast_processing_indicator
```

Whichever line is parsed last wins; the other is silently overwritten. The create callback (or update callback, depending on order) never runs. There is no warning.

**Fix:** distinct method names, each delegating to the shared implementation:

```ruby
after_create_commit :_broadcast_processing_indicator_on_create
after_update_commit :_broadcast_processing_indicator_on_update

private

def _broadcast_processing_indicator_on_create
  _broadcast_processing_indicator
end

def _broadcast_processing_indicator_on_update
  return unless saved_change_to_status?
  _broadcast_processing_indicator
end

def _broadcast_processing_indicator
  broadcast_replace_to([post, :processing_indicator], target: "processing-indicator",
                       partial: "shared/processing_indicator", locals: { post: post })
end
```

If your tests cover only the update path (or only the create path), the missing callback won't show up until production. Cover both events in specs whenever both are declared.

## Memoized aggregates rendered by synchronous broadcasts go stale — in production and in specs

`broadcast_replace_to` (the synchronous form) renders the partial **on the same Ruby instance that triggered the callback**. If the partial calls a memoized method like `post.processing_count` (`@processing_count ||= …`), the broadcast captures the first value computed and reuses it on every subsequent broadcast from that instance — even after new records change the underlying count.

**This is a production bug, not just a spec problem.** A background job (e.g. `ProcessJob`) that loads one `Post` instance and then calls `finish_processing!` on each of N records will trigger N `after_update_commit` callbacks, all rendering the partial against the same `post` object. The first callback memoizes the count; the last callback (which should render count = 0 and hide the indicator) re-renders the stale value instead, leaving the indicator permanently visible until the user reloads. This exact scenario was observed in production with 6 records finishing processing in sequence.

The pattern also surfaces in specs because you keep one instance around and call it repeatedly:

```ruby
# Wrong — memo locked at first read
3.times { create(:comment, post:, status: :processing) }
expect(post.processing_count).to eq(3)
create(:comment, post:, status: :processing)
expect(post.processing_count).to eq(4)  # fails: still 3
```

**The real fix: don't memoize.** If an aggregate is read by a broadcast template, remove `||=` and recompute on every call. The query is usually cheap (indexed COUNTs), and avoiding memoization is safer than any cache-invalidation scheme:

```ruby
# Right — always queries the DB
def processing_count
  processing_klasses.sum { |k| k.where(post_id: id, status: %w[pending processing]).count }
end
```

**Workaround if you must memoize** (e.g. the query is genuinely expensive): clear the ivar explicitly in the broadcast wrapper before calling `broadcast_replace_to`, so each broadcast gets a fresh computation:

```ruby
def _broadcast_processing_indicator
  @processing_count = nil   # bust memo before each broadcast
  broadcast_replace_to(...)
end
```

The same trap applies any time a model exposes a memoized aggregate (`unread_count`, `total_cents`, etc.) that a broadcast template reads.

## `broadcast_action_to` with no content falls back to `to_partial_path` — use `render: false` for payload-free actions

When you call `broadcast_action_to` (or the equivalent via `broadcast_replace_to`) without specifying any content option (`html:`, `partial:`, `template:`, `content:`), Turbo's `broadcast_rendering_with_defaults` falls through to:

```ruby
o[:partial] ||= to_partial_path
```

For a Post model, `to_partial_path` returns `"posts/post"`. Turbo then tries to render `app/views/posts/_post.html.erb` — which typically doesn't exist. You get:

```
ActionView::MissingTemplate:
  Missing partial posts/_post with {locale: [:en], formats: [:html], ...}
```

This catches you when adding custom Turbo Stream actions (like a client-side `:redirect`) that carry their payload purely in element attributes, not in a rendered template. The action just needs a `<turbo-stream action="redirect" target="https://..."></turbo-stream>` tag — no template required.

**Fix:** pass `render: false` to suppress partial rendering:

```ruby
broadcast_action_to(
  [self, :creation],
  action: :redirect,
  target: helpers.post_url(self),
  render: false  # redirect carries only the target URL — no template needed
)
```

`broadcast_rendering_with_defaults` checks `render == false` before falling back to `to_partial_path`, so the early return skips partial lookup entirely. The `<turbo-stream>` tag still gets its `action` and `target` attributes from the call's kwargs.

The same trap applies to any custom Turbo Stream action where the client reads data from element attributes rather than rendered HTML.

## URL helpers in model callbacks and jobs need `default_url_options[:host]`

`_url` helpers (as opposed to `_path` helpers) generate full URLs including the scheme and host. Rails URL helpers read the host from:

1. The current request's host (inside a controller)
2. `Rails.application.routes.default_url_options[:host]` (everywhere else)

Model callbacks (`after_update_commit`, etc.) and background jobs run outside any request context, so they use option #2. In development and production, `config.action_mailer.default_url_options = { host: "..." }` is commonly set in environment files — but that only covers the mailer's URL helpers, not `Rails.application.routes.url_helpers`. If `default_url_options[:host]` is not configured for the routes, any `_url` call from a model or job raises:

```
ArgumentError: Missing host to link to! Please provide the :host parameter,
  set default_url_options[:host], or set :only_path to true
```

**In test specs** (model specs, job specs), there's no request context and usually no `default_url_options[:host]` configured. The fix is one line in `spec/rails_helper.rb`, before the `RSpec.configure` block:

```ruby
Rails.application.routes.default_url_options[:host] = "www.example.com"
```

**In production/development**, if a model callback or job needs full URLs, set the host in the appropriate environment file. This project sets only the mailer's host, so a `_url` helper called outside a request or a mailer raises until this is added to `config/environments/production.rb`:

```ruby
Rails.application.routes.default_url_options = { host: "playempire.net", protocol: "https" }
```

This is separate from `config.action_mailer.default_url_options` — the routes helper and the mailer helper draw from different option stores. If you only set the mailer one, model/job `_url` calls will still raise.

## Beware Brakeman false-positives on `UNION ALL` strings

If you assemble a `UNION ALL` query by interpolating association names into a SQL string (even from a frozen, code-defined constant), Brakeman flags it as potential SQL injection. The fix isn't to silence Brakeman — refactor to N small `scope.count` calls and sum in Ruby. For the sizes involved here (≤10 processable classes per post), the perf difference vs a single UNION query is negligible, and the code passes both Brakeman and code review without further argument.

## SolidCable in production: the `polling_interval` YAML footgun

In production this app uses `adapter: solid_cable` (Postgres-backed Action Cable, no Redis). The gem parses its duration config with this code (`solid_cable/lib/solid_cable.rb`):

```ruby
def parse_duration(duration, default:)
  *amount, units = duration.to_s.split(".")
  amount.join(".").to_f.public_send(units)
end
```

It expects a **string** like `"0.5.seconds"` — splits on `.`, treats the last piece as the duration method to call (`seconds`, `day`, etc.).

The trap: in `config/cable.yml`, writing `polling_interval: 0.5` lets YAML parse `0.5` as a **Float**. Then `parse_duration` does `"0.5".split(".") → ["0", "5"]`, takes `"5"` as the units, and raises `NoMethodError: undefined method '5' for an instance of Float`. The listener thread's `listen` loop calls `sleep ::SolidCable.polling_interval` on its first iteration and dies immediately — and once dead, the adapter never recreates it (`@listener ||= …` keeps the dead reference). No broadcasts are ever delivered to subscribed WebSockets for the life of the process.

**Fix:** quote duration values as strings with a unit suffix.

```yaml
production:
  adapter: solid_cable
  polling_interval: "0.5.seconds"
  message_retention: "1.day"
```

`message_retention: 1.day` (unquoted) happens to work because `1.day` is not valid YAML number syntax, so YAML hands it through as the string `"1.day"`. Quote it anyway — relying on YAML's "this isn't a number, must be a string" disambiguation is exactly the kind of footgun that bit `polling_interval`.

## Diagnosing "Turbo Stream broadcasts not arriving in browser"

Symptom shape: the page renders, the WebSocket connects and `confirm_subscription` arrives, then only pings — no Turbo Stream frames. Hard-reloading the page shows the latest data, so the model callback and the AR/job side are fine. Something between "broadcast was called" and "browser sees the frame" is silently swallowing it.

Order to investigate, cheapest first:

1. **Confirm broadcasts are being written to the DB.** Count the rows `solid_cable_messages` gained for the stream in the last minute (`channel` holds the stream name; `cable-monitoring.md` § "Broadcast volume" has the query). If the expected broadcasts are there, writes are fine and the problem is downstream (delivery). If they aren't, the problem is upstream (callback didn't fire, wrong stream, etc.). The logs don't answer this: this project turns off (`config/cable.yml`) Solid Cable's `autotrim`, which is what logged a `SolidCable::TrimJob` pair per broadcast (`cable-monitoring.md` § "Trimming on a schedule").

2. **Capture stderr in your log pipeline.** SolidCable's listener runs in a background Ruby thread with `Thread.current.report_on_exception = true`, which writes uncaught exceptions to `$stderr`. BetterStack's Vector setup captures stdout only by default, so a dying listener thread is **invisible** — you see successful writes and silent non-delivery. Merge stderr → stdout at the container entrypoint:
   ```bash
   exec "${@}" 2>&1   # in bin/docker-entrypoint
   ```
   The thread's backtrace then shows up in the logs and almost always names the bug. This single change is the highest-leverage debugging move; do it before anything else.

3. **If stderr capture isn't wired up yet, instrument the listener loop.** Alias `ActionCable::SubscriptionAdapter::SolidCable::Listener#broadcast_messages` from an initializer, increment a counter, and `Rails.logger.info` a heartbeat every N polls plus a per-message log. The signals:
   - No heartbeats at all → listener thread never lived past its first iteration (fix stderr capture, find the exception).
   - Heartbeats then they stop → thread died mid-life.
   - Heartbeats continue but no per-message logs after a known broadcast → `broadcastable` query isn't matching (investigate `channel_hash` vs subscriber map keys).
   - Per-message logs appear but no "delivering" line → in-memory channel-map lookup miss (e.g. encoding mismatch).

**Anti-pattern:** don't theorize fixes before capturing stderr. Encoding mismatches, frozen-string issues, autoload races, etc. are all plausible failure modes for this code path, and you can lose hours patching them speculatively while the real exception is sitting in a stderr buffer nobody is reading. Get the backtrace first, then fix what it points to.
