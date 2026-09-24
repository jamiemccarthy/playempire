# Testing Turbo flows in system specs

System specs run Capybara → Selenium → headless Chrome (`--headless=new`). The interaction between WebDriver, Turbo, and Action Cable produces a small zoo of flakes that all look like the same vague "click didn't work" symptom but have distinct causes and fixes. Two helper files do the heavy lifting:

- `spec/support/system_click_helpers.rb` — `js_click_button`, `js_click_link`, `robust_fill_in`, `click_button_accepting_confirm`
- `spec/support/system_authentication_helpers.rb` — `sign_in_as`

**Use these, not bare `click_button` / `fill_in` / `accept_confirm`.** The reasons follow.

## The three helpers — purpose and when each is required

- **`js_click_button text`** — for any form-submitting button or navigating link click. Fires a synthetic DOM `click()` via `execute_script` to bypass Selenium's WebDriver coordinate-dispatch layer, which sometimes silently drops the resulting `submit` event (see Problem A below). `js_click_link` is the link-click equivalent and accepts `find_link`'s options (e.g. `match: :first`). Use these for **every** form-submitting button or navigating link in system specs — the flake is intermittent in dev and often *deterministic* in CI (same example fails every run because timing is stable), so "reproducible, not flaky" doesn't rule it out.

- **`robust_fill_in locator, with:, **options`** — for **all text input in system specs**. Tries `fill_in` first (so input/change events fire naturally for Stimulus controllers), then verifies the value stuck; if not, sets via JS and dispatches `input`+`change`. Accepts the same extra options as `fill_in` / `find_field` (e.g. `match: :first` for repeated field names like `sections[][name]`). The `autofocus: true` case is the most common trigger, but the identical drop can hit any field once the Chrome session has accumulated enough prior interactions. **Rule: use `robust_fill_in` for every `fill_in` call in system specs, without exception.** Bare `fill_in` is only safe in request specs (no browser) and unit tests.

- **`click_button_accepting_confirm text`** — replaces `accept_confirm { click_button "..." }`. Stubs `window.confirm = () => true` in the same `execute_script` as the click, atomically — Capybara's `accept_confirm` registers its dialog handler asynchronously and races Turbo's synchronous `window.confirm` call inside the click handler.

## Problem taxonomy

Five distinct problems hide behind the "click didn't work" symptom. Knowing which one you're hitting determines the fix.

### Problem A — Selenium WebDriver native click silently doesn't fire `submit`

The well-documented "click flake." Selenium's WebDriver protocol sends a synthetic PointerEvent to the element's center coordinates. Under headless Chrome, when the browser session has accumulated state from prior interactions (e.g. many form submissions in the same session), the Nth form-submitting click arrives at the browser but Chrome's internal focus or event-dispatch machinery drops the `submit` propagation. No exception is raised; `click_button` returns immediately; the form never posts; the server never sees the request.

Symptoms:
- `click_button "Sign in"` returns immediately, no exception.
- The form's `submit` event never fires.
- The server's `SessionsController#create` is never hit (no request log line, no DB writes).
- 5 seconds later, `expect(page).to have_no_field("Password")` times out — the page is exactly as it was before the click.

It's intermittent: typically the *Nth* form-submitting click within a single browser session fails, where N depends on prior test order, render timing, and Chrome build. We chased this for hours — it is **not** recaptcha, not Turbo, not a stale Stimulus handler, not viewport, not a disabled button. It's a Chrome-native-click quirk under WebDriver.

**Fix:** `js_click_button` — synthetic DOM-level click via `execute_script`. The DOM's `HTMLElement.click()` fires a synthetic click that propagates exactly like a user click — including triggering `submit` on the surrounding form, with the button as the submitter (so `data-turbo-confirm` is read normally).

```ruby
# spec/support/system_click_helpers.rb
module SystemClickHelpers
  def js_click_button(text)
    el = find_button(text)
    page.execute_script("arguments[0].click()", el)
  end

  def click_button_accepting_confirm(text)
    el = find_button(text)
    page.execute_script(<<~JS, el)
      window.confirm = () => true;
      arguments[0].click();
    JS
  end
end
```

**Status: fully mitigated** via `js_click_button`. The same flake hits link clicks that navigate — `js_click_link` is the equivalent fix.

The same flake also hits **any element whose click triggers a JS event handler the test depends on**, including:

- A `<label class="starter-card">` wrapping a hidden radio input — the Stimulus controller listens for the radio's `change` event and populates downstream form fields; native `.click()` on the label registers to WebDriver but the inner radio's `change` event sometimes doesn't fire. Symptom: form submission unexpectedly stays on the new-post page; screenshot shows the card selected but downstream description fields empty.

- A `<article class="*-card__body" data-action="click->*-modal#open">` (or similar card-body opener for Stimulus modals) — native WebDriver click doesn't fire the `click` Stimulus action; the modal never opens. Symptom: `expect(page).to have_css("dialog.*-modal[open]")` times out. In the full-suite random-order run this only surfaced after ~500+ examples because that's how much browser state it takes to make the card-body click unreliable.

**Fix:** generalize the same pattern — `js_click(selector, **options)` for arbitrary elements, or `page.execute_script("arguments[0].click()", el)` when you already have a Capybara element reference:

```ruby
def js_click(selector, **options)
  el = find(selector, **options)
  page.execute_script("arguments[0].click()", el)
end
```

After the `js_click`, **add a sync assertion that verifies the JS handler actually ran**. The synthetic click is reliable, but Capybara still moves on before the resulting DOM mutation completes. Example for a card that populates downstream fields via Stimulus:

```ruby
js_click(".starter-card", text: "Demo Post")
expect(find_field("post_summary").value).not_to be_blank  # Stimulus fired
robust_fill_in "post_title", with: "My Post"
js_click_button "Create Post"
```

Without the sync, the next interaction can race the Stimulus handler — the field fill might overwrite a value Stimulus is about to write, or the submit can fire before the radio reports `:checked` to the form's validity check.

### Problem B — Accumulated browser state within a spec file causes `sign_in_as` to fail

Capybara reuses the same Chrome subprocess across all examples in a file. When a test scrolls the window, injects DOM nodes, and opens a component with `capture:true` window event listeners (e.g. the BTP popover), Chrome's internal event-dispatch state accumulates. The *next* example's `before { sign_in_as(user) }` runs in that contaminated browser: `js_click_button "Sign in"` fires the synthetic click but Chrome drops the form's submit event (Problem A triggered by accumulated state). The test body never runs; the failure surfaces in `before(:each)` at the `have_no_field("Password")` assertion.

Scroll position alone is a milder form of the same problem: `window.scrollTo(0, docTop)` leaves `window.scrollY` non-zero, which changes the coordinates Chrome uses for element hit-testing and can nudge the browser toward the Problem A failure mode without the full accumulation of DOM mutation + listener registration.

**Fix at the describe level:** add an `after` hook. The right tool depends on how much state the test accumulates:

```ruby
# Sufficient when the test only scrolls (resets position, not Chrome's event state):
after { page.execute_script("window.scrollTo(0, 0)") rescue nil }

# When the test also injects DOM or opens event-listener-heavy components,
# Capybara.reset_session! clears cookies and navigates to about:blank but does
# NOT restart Chrome — Chrome's internal accumulated event-dispatch state persists,
# and Problem A can still fire on the next example's sign_in_as. Partial improvement
# only.

# Full fix when accumulated Chrome state causes sign_in_as failures: quit the
# driver. This terminates the Chrome subprocess; Capybara starts a fresh one on
# next access. Capybara 3.35+ ignores InvalidSessionIdError on quit automatically.
after { page.driver.quit }
```

`page.driver.quit` costs a Chrome startup per example (~1–2s), but is the only thing that fully clears the accumulated event-dispatch state that causes Problem A. Use it only for files that do heavy DOM mutation + scroll + popover-with-window-listeners. `Capybara.reset_session!` remains appropriate for cross-file scroll-state cleanup (Problem C), where the goal is only clearing cookies and scroll position.

**Status: mitigated for intra-file leakage.** Cross-file leakage is Problem C.

### Problem C — Cross-file accumulated browser state causes `sign_in_as` to fail

Even with Problem A's fix in place and Problem B mitigated within the file, the full-suite run can still fail on a scroll-heavy spec late in the suite. After ~970 examples worth of browser interactions, the browser accumulates entropy that makes `sign_in_as` unreliable *specifically when that test runs late in the suite*. The exact mechanism isn't pinned: non-zero `scrollY` carrying across files, session history growth, or interaction with the RecaptchaVerifier stub.

The failure is always at the same assertion:
```
Failure/Error: expect(page).to have_no_field("Password", wait: Capybara.default_max_wait_time)
  expected not to find visible field "Password" that is not disabled, found 1 match: ""
```

**Workaround:** `Capybara.reset_session!` in both `before(:all)` and `after(:all)` on scroll-heavy spec files. `before(:all)` clears accumulated state from *preceding* files (directly addressing the sign_in_as failure symptom). `after(:all)` prevents *this* file's scroll manipulation from contaminating files that follow.

```ruby
before(:all) { Capybara.reset_session! rescue nil }
after(:all)  { Capybara.reset_session! rescue nil }
```

`rescue nil` guards against `Capybara.reset_session!` raising a WebDriver error when Chrome has crashed or the session driver is in a bad state. It does **not** catch SIGINT (`Interrupt` is `Exception`, not `StandardError`) and does not guarantee these hooks run after a `^C` — that depends on where in RSpec's abort sequence the signal lands.

For specs that are still unreliable after `reset_session!` (because the problem is Chrome's process-level event state, not just cookies/scroll position), use `page.driver.quit` in `after(:each)` — see Problem B. Status: mitigated on all currently affected files. Remaining skips are geometry-only (Problem D), not sign_in_as flakes.

**Relationship to `^C` mid-run:** A single failure on the first run *after* a `^C`-interrupted run is almost always Problem C coincidence, not causation. Chrome starts fresh on every `bundle exec rspec` invocation (new subprocess, in-memory profile, no cookie persistence). `^C` cannot leave the browser in a state that persists to the next run. The DB is also unaffected — Postgres rolls back any open transaction automatically when the AR connection closes on process exit, so transactional-fixture cleanup is guaranteed. If only one run fails and subsequent runs pass, the `^C` was irrelevant.

### Problem D — Viewport height is not controllable per-example in Capybara

Not a flake — a fundamental limitation. Some geometry assertions require a specific relationship between popover height, trigger position, and viewport height. For example, the "prefers below when both clip" branch of the flip-above logic requires a viewport shorter than the popover, which can't be arranged by injecting DOM spacers. `driven_by` sets viewport size once for the session; there's no per-example viewport resize API that's reliable across headless Chrome versions.

**Status: not fixable in Capybara.** These tests must remain skipped; verify by eye or via JS unit tests.

### Problem E — `accept_confirm` / `dismiss_confirm` cannot intercept Turbo's `window.confirm` call

Capybara's `accept_confirm { ... }` and `dismiss_confirm { ... }` work by registering a Selenium WebDriver alert-handler before the block yields, then waiting for the browser to surface a native confirm dialog after the click. Turbo's `data-turbo-confirm` mechanism breaks this: Turbo calls `window.confirm` **synchronously inside the click event handler**, which itself runs synchronously inside `execute_script`. The entire confirm — call and resolution — completes within that JS execution context, before `execute_script` returns to Ruby. No WebDriver-visible native dialog is ever shown, so Selenium times out with `Capybara::ModalNotFound`. Native WebDriver click without `execute_script` has the same problem: Turbo's listener fires synchronously on the same tick.

**Fix:** stub `window.confirm` in JavaScript *before* firing the click:

```ruby
# Accept (confirm): use the existing helper
click_button_accepting_confirm "Delete"

# Dismiss (cancel): same pattern, return false
el = find_button("Delete")
page.execute_script(<<~JS, el)
  window.confirm = () => false;
  arguments[0].click();
JS
expect(record.reload.status).to eq(original_state)
```

The stub persists on `window` for the lifetime of the page, but navigation on the next example resets it. It does not affect other examples.

**Status: fully mitigated.**

## `fill_in` silently drops keystrokes

Same family of bug as the click flake, different victim. Symptoms:

- `fill_in "Name", with: "My Post"` returns successfully, no exception.
- Immediately after, `find_field("Name").value` is `""`.
- The form posts with an empty name → server-side `validates :name, presence: true` fails → controller re-renders `:new`.
- If the form view doesn't render `@model.errors`, the re-rendered page looks identical to the fresh one. The test then times out on a confusing downstream `have_text` — same URL, same visible content, no clue what went wrong.

**Trigger: any text field in a long-lived Chrome session.** The most common and easily-diagnosed case is `autofocus: true` — the browser auto-focuses the field on parse; Capybara's `Element#set` does `click → clear → send_keys(value)`; clicking an *already-focused* element occasionally produces a degenerate CDP event sequence where the click is acknowledged but `send_keys` characters are not delivered. But the drop also happens on *non-autofocus* fields once the session has accumulated enough prior interactions (many form submissions, DOM mutations, pointer events). The full-suite ordering failures surfaced this: `sign_in_as` was filling email and password without `robust_fill_in`, and both fields drop silently after ~500+ examples worth of browser state accumulation — even though neither field has `autofocus`.

**Fix: `robust_fill_in` everywhere.** Replace every bare `fill_in` in system specs — not just autofocus fields. This includes:
- Login forms (`sign_in_as`)
- Modal edit forms (`fill_in "Body"`, etc.)
- Batch-create dialogs (`fill_in "sections[][name]", match: :first`)
- Any other text input in a spec of type `:system`

**Diagnostic shortcut for "fill_in didn't stick" mysteries:** immediately after the `fill_in`, run `page.evaluate_script("document.querySelector('input[name=\\"...\\"]').value")` and compare to the value you tried to set. If empty, this is your flake.

**Don't waste time on these — they look plausible but don't fix it:**
- Waiting for `document.readyState === 'complete'`
- Waiting for `turbo:load`
- Bumping `Capybara.default_max_wait_time` (auto-wait is for *finding* elements, not retrying interactions that silently no-op'd)
- Disabling Turbo cache previews
- Clicking the field first to "ensure focus" before `fill_in`

## `sign_in_as` helper

```ruby
# spec/support/system_authentication_helpers.rb
def sign_in_as(user, password: "password")
  allow(RecaptchaVerifier).to receive(:verify).and_return(true)
  visit new_session_path
  robust_fill_in "Email address", with: user.email_address  # fill_in drops keystrokes in long sessions
  robust_fill_in "Password", with: password                 # same — never use bare fill_in here
  js_click_button "Sign in"
  # Selenium's click returns before the post-login redirect lands; without
  # this wait, a follow-on `visit` races the Set-Cookie response and
  # arrives unauthenticated.
  expect(page).to have_no_field("Password", wait: Capybara.default_max_wait_time)
end
```

The `RecaptchaVerifier.verify` stub is on the class itself — both the test thread and the Puma server thread see it (same Ruby class object, shared across threads in the process).

### Sign-in + navigation is a single synchronous sequence

`sign_in_as(user)` ends when `have_no_field("Password")` passes — the server has set the auth cookie and the Turbo redirect has *started*, but the destination page may still be loading. Calling `visit some_path` immediately afterwards can race that redirect, putting the browser into an ambiguous state. Symptoms are intermittent failures at the `have_no_field("Password")` assertion in the **next** example's `before` hook:

```
Failure/Error: expect(page).to have_no_field("Password", wait: ...)
  expected not to find visible field "Password" that is not disabled, found 1 match: ""
```

This looks like the *current* example's sign-in failed, but it actually means the *previous* example left the browser mid-redirect, and the current sign-in walked into that state.

**Fix:** consolidate sign-in + navigation + arrival assertion into one `before` block. The arrival assertion gives Capybara something to wait on that only resolves when the full page is loaded.

```ruby
before do
  sign_in_as(user)
  visit new_post_path           # navigate while auth cookie is fresh
  expect(page).to have_css(".starter-card")  # sync: confirms full page load
end
```

The test body then starts from a fully-loaded, known page state and can omit its own `visit` call.

**Anti-pattern (racy):**
```ruby
# Flaky: the visit inside the test body races the sign_in_as Turbo redirect.
before { sign_in_as(user) }

it "shows starter cards" do
  visit new_post_path  # ← can arrive before sign_in_as redirect completes
  expect(page).to have_css(".starter-card")
end
```

This is especially prone to fail when the previous example caused significant browser state churn (scroll, DOM mutation, open popovers) — the same conditions that predispose Chrome to Problem A/B. The visit-in-body pattern is fine when the sign-in redirect goes to a "neutral" page that your test doesn't immediately navigate away from; it becomes fragile when tests share a `before { sign_in_as }` and then each independently visit a different page.

## Sync points and timing

### Querying the DB right after a click races the request

Capybara's auto-wait is only attached to *page* matchers (`have_text`, `have_current_path`, `have_button`, etc.). Raw ActiveRecord calls have no waiting at all. So this is a race:

```ruby
js_click_button "Create Post"
post = user.posts.find_by!(name: "My Post")  # RecordNotFound in CI
```

`js_click_button` returns as soon as Chrome dispatches the synthetic click — Turbo's `fetch`, the server handler, and the DB commit haven't necessarily happened yet. On a fast laptop the request finishes within microseconds and the next line just works; CI is slower and the row isn't there yet. Classic "passes locally, flakes in CI."

This is **not** a transaction-visibility or threading issue. Rails 5.1+ system tests share a single AR connection across the test thread and Puma's request thread, so once the request commits the test thread sees the write on the next query. The problem is purely "did the request finish yet."

**Fix:** put a page assertion between the click and the DB query.

```ruby
js_click_button "Create Post"
expect(page).to have_text("My Post")        # blocks until destination page renders
post = user.posts.find_by!(name: "My Post")
expect(page).to have_current_path(post_path(post))
```

This applies equally to form submits that redirect — `js_click_button` after a submit needs a path/DOM anchor before `record.reload`:

```ruby
js_click_button "Update Section"
expect(page).to have_current_path(post_section_path(post, section))  # gate
expect(section.reload.primary_category).to eq(category2)
```

**Real failure examples that surfaced this pattern:**

*New-comment dialog, category_id persistence:*
```ruby
# BEFORE (flaky ~1/30 runs): ActiveRecord::RecordNotFound: Couldn't find Comment...
js_click_button "Create"
comment = post.comments.find_by!(name: "Alice Smith")

# AFTER (stable): sync on the broadcast row, which only appears after the
# create transaction commits and the index re-renders via Turbo redirect.
js_click_button "Create"
expect(page).to have_text("Alice Smith")  # broadcast row visible
comment = post.comments.find_by!(name: "Alice Smith")
```

*Post create with flash:*
```ruby
# BEFORE (flaky): ActiveRecord::RecordNotFound: Couldn't find Post...
js_click_button "Create Post"
post = user.posts.find_by!(name: "My Custom Post")

# AFTER (stable): flash only renders after the redirect response arrives.
js_click_button "Create Post"
expect(page).to have_text("Post created.")
post = user.posts.find_by!(name: "My Custom Post")
```

Choose whichever post-submit UI change is most natural for the action: flash message, path change, row appearing via broadcast, modal closing, button label changing. All have the same effect — they give Capybara something to wait on while the request commits.

### `have_current_path` is not a sync point when the redirect lands on the same URL

Clicking "Publish" on `/posts/slug` and getting redirected back to `/posts/slug` — `have_current_path(...)` passes immediately because the URL never changed. The browser is mid-fetch; the page hasn't re-rendered. `post.reload.published?` reads stale data.

**Synchronize on a visual change** that only appears in the live response:

```ruby
js_click_button "Publish"
expect(page).to have_button("Unpublish")  # blocks until live response renders
expect(post.reload.published?).to be true
```

Same for `change { count }` matchers wrapped around a click. For deletions *from an index*, the natural sync point is `expect(page).not_to have_text(entity.name)`. For deletions *from a show page*, the redirect goes to the index (different URL), so `have_current_path(index_path)` is valid.

### Turbo page cache compounds same-URL syncs

When a redirect points back to a URL already in Turbo's page cache, Turbo can show the cached version and update `window.location` *before* the live fetch returns. Same fix: gate on DOM content that only comes from the live server response.

### `execute_script` returning `nil` is normal

If `page.execute_script("arguments[0].click()", el)` returns `nil`, the click triggered a navigation that destroyed the JS context before the script could return. That's expected — don't try to inspect the return value of a click that navigates.

### Streams and Frames don't navigate; sync on DOM mutation

For controllers that respond with `turbo_stream` (in-place insert/replace/remove), the URL doesn't change and the page never reloads — Turbo mutates the existing DOM. `have_current_path` is doubly useless here. Sync on the actual DOM change: assert the new element appears, the replaced element shows new content, or the removed element is gone (`have_no_css`, `have_no_text`).

`<turbo-frame>` navigations are similar: clicking a link inside a frame swaps the frame's contents but leaves the page's URL alone. The sync point is content inside the frame, not the location bar.

## Geometry and position assertions in headless Chrome

### `position:fixed` popovers are off-viewport in headless Chrome

A `position:fixed` popover (e.g. the belongs-to picker) is positioned via `getBoundingClientRect()` on its trigger. When the trigger is near the *bottom* of a scrollable modal (turbo-frame with `overflow-y: auto`), Selenium auto-scrolls the trigger to the bottom edge of the frame before clicking, putting the popover below the 900px viewport. WebDriver's `isDisplayed()` returns `false` for off-viewport elements, so Capybara's `find(..., text:)` and `el.text` both return `""` — even though the element is in the DOM with the correct content.

**Diagnosis tool:**
```ruby
all(".btp-candidate", visible: :all).each do |el|
  puts "visible=#{el.visible?} text=#{el.text.inspect} hidden=#{el['hidden'].inspect}"
end
```
`visible=false` + `text=""` + `hidden=false` → off-viewport, not CSS-hidden.

**Fix:**
1. Scroll the trigger to the *top* of its scroll container before clicking:
   ```ruby
   page.execute_script(
     "arguments[0].scrollIntoView({block: 'start', behavior: 'instant'})", trigger_el
   )
   ```
   `block: 'start'` ensures maximum viewport space below the trigger for the popover.

2. Use a JS click instead of WebDriver click to avoid coordinate-intercept errors:
   ```ruby
   page.execute_script("arguments[0].click()", trigger_el)
   ```

3. Find candidates by their `data-param` attribute with `visible: :all`, then JS-click:
   ```ruby
   el = find(".btp-popover[data-open] .btp-candidate[data-belongs-to-picker-label-param='Alpha']",
             visible: :all)
   page.execute_script("arguments[0].click()", el)
   ```

4. For filter assertions, check the `[hidden]` attribute (set by Stimulus filter), not visual text:
   ```ruby
   expect(page).to have_css(".btp-candidate[hidden][data-belongs-to-picker-label-param='Beta']",
                             visible: :all)
   ```

### Capybara `el.text` returns `""` for off-viewport elements

Even with `visible: :all`, Capybara's `el.text` calls Selenium's `getText()` which only returns rendered text for elements that are "displayed" in WebDriver's sense (non-zero bounding box intersecting the viewport). Off-viewport elements return `""`. This affects:
- `have_css(".btp-candidate", text: "Alpha")` — fails even globally
- `all(".btp-candidate").map(&:text)` — returns `["", "", ""]`

**Workaround:** find by a data attribute that carries the value:
```ruby
find("[data-belongs-to-picker-label-param='Alpha']", visible: :all)
```

### `within` works for scoping — but text assertions inside still need `visible: :all`

`within ".btp-popover[data-open]"` correctly scopes to the open popover's DOM subtree. However, if the popover's child elements are off-viewport, normal `have_css(..., text:)` assertions inside `within` still fail (same root cause as above). Use `visible: :all` plus data-attribute selectors inside `within` blocks when dealing with position:fixed popovers.

## `<dialog>` ESC key is unreliable across sequential examples

**Symptom:** `find_field("Body").send_keys(:escape)` passes in isolation but fails when run after other examples in the same file. The native `cancel` event isn't fired because headless Chrome requires real keyboard focus inside the dialog, and prior examples can leave focus in an unexpected state.

**Fix:** dispatch the `cancel` event directly via JS:

```ruby
page.execute_script(
  "document.querySelector('dialog.comment-modal').dispatchEvent(" \
  "new Event('cancel', {bubbles: false, cancelable: true}))"
)
```

This tests the same code path (the Stimulus `cancel` listener) without the keyboard-focus dependency.

## Testing broadcasts

### `have_broadcasted_to` stream name mismatch

`have_broadcasted_to([post, :comments]).from_channel(Turbo::StreamsChannel)` does **not** match the actual broadcast. `Turbo::StreamsChannel.broadcasting_for` prepends a `"turbo:streams:"` prefix to produce the subscription name, but the raw stream used internally by `broadcast_replace_to` doesn't have that prefix. The `from_channel` form looks up by the wrong key and the matcher misses.

**Fix:** compute the raw stream name directly:

```ruby
stream = Turbo::StreamsChannel.send(:stream_name_from, [post, :comments])

expect {
  comment.update!(status: :stale)
}.to have_broadcasted_to(stream)
```

Passing the raw string skips the `broadcasting_for` prefix logic entirely and matches what Turbo actually broadcasts on.

### `have_broadcasted_to` captures intent server-side; system specs don't see the resulting DOM mutation

The Rails `test` ActionCable adapter (set in `config/cable.yml` for the `test` env) buffers broadcast payloads so that `have_broadcasted_to` can match against them, but it **does not** deliver those payloads to any subscriber over a WebSocket. There is no real WS connection in headless Chrome during system specs. So you can assert at the model/controller level that a broadcast was *sent* with the right payload, but you cannot drive an in-browser DOM mutation from a broadcast in a system spec.

Practical consequence: when a save triggers a `broadcast_remove_to` + `broadcast_prepend_to` to move a row across DOM sections, the system spec can verify (a) the modal closes, (b) the database persists the change, and (c) `have_broadcasted_to` saw the broadcast — but it cannot verify (d) the user-visible row movement. That last gap can only be tested manually in a real browser.

The one way a system spec *can* observe a broadcast's DOM mutation is a two-browser spec, where a second session is actually subscribed to the channel — see the next subsection.

### Verifying a broadcast's DOM mutation lands: two-browser specs

The gap above — `have_broadcasted_to` proves a broadcast was *sent*, not that an open page's DOM changed — is closed by a **two-browser spec**: hold one browser on the page that should receive the broadcast, make the change from a second Capybara session, and assert the first page mutates on its own, having never reloaded. `spec/system/messages_spec.rb` is the working example (a telegram sent from a second browser lands in the recipient's open play page's transcript and unread count).

Why it works:

- `spec/support/action_cable.rb` swaps the Action Cable adapter to `async` for `type: :system` specs. The Capybara server runs in this process, so `async` actually pushes the broadcast over the real WebSocket to the subscribed headless Chrome — unlike the `test` buffer that backs `have_broadcasted_to`. This is what lets a system spec observe the mutation.
- `Capybara.using_session(:name) { ... }` opens an independent Selenium session with its own cookie jar, so two different players can be signed in concurrently against the same test server.

The shape:

```ruby
Capybara.using_session(:recipient) do
  sign_in_as(recipient_user)
  visit game_play_path(game)
  wait_for_subscription            # never send before the browser is subscribed
  expect(page).to have_css("#messages-unread-count", text: "0")
end

Capybara.using_session(:sender) do
  sign_in_as(sender_user)          # own cookie jar, a different signed-in user
  visit game_messages_path(game)
  within(".pe-messages__compose") do
    robust_fill_in "Body", with: "fall back"
    js_click_button "Send"
  end
end

Capybara.using_session(:recipient) do
  expect(page).to have_css("#messages-unread-count", text: "1")
end
```

Rules and gotchas:

- **Subscribe before broadcasting.** The `wait_for_subscription` pattern (from `play_spec.rb`) waits for `turbo-cable-stream-source[connected]` on the receiving page before the sender acts; a broadcast that lands before the subscription is live is simply dropped. Open the recipient session first, wait, then send.
- **Don't share the sign-in.** Each `using_session` carries its own cookies; call `sign_in_as` per session with that session's user.
- **A session keeps its page.** Returning to `:recipient` resumes that browser's page untouched — which is exactly how you assert "no refresh happened."
- **Assert on the DOM, not `have_broadcasted_to`, for the arrival.** The whole point is the page changed by itself; if the DOM doesn't move, the broadcast effectively did not arrive.
- **The author is often excluded from their own broadcast.** A service like `MessageBroadcast` skips the sender, so only a *different* user's page reflects the message — pick the recipient accordingly or the assert fails because nothing was sent.
- **Two-browser specs are the slow end.** Each scenario spins up additional Chrome contexts. Reserve them for the genuinely real-time behaviors — a message or a flash arriving live — and use the request + service specs for everything else.

## Test configuration

### Use transactional fixtures, not DatabaseCleaner

```ruby
config.use_transactional_fixtures = true
```

Since Rails 5.1, the test process pins a single AR connection across the test thread and Capybara's Puma thread — transactional fixtures work for system specs. The "browser is a different thread with a different connection so we need truncation" claim is pre-2017 and stale. DatabaseCleaner with truncation is meaningfully slower per-test and adds a dependency for no benefit.

### Disable rack-attack per example

`Rails.cache` is solid_cache (Postgres-backed). Rack::Attack throttle counters land in the same DB transaction as everything else but still accumulate within a single example, and sign-in throttle counters leak across examples — both manifest as sporadic 429s that look like sign-in failures.

Use `NullStore` so rack-attack is effectively a no-op. Wrap in `around` so the original store is restored — `spec/requests/rate_limiting_spec.rb` opts back in with its own `MemoryStore` to actually test throttling.

```ruby
config.around(:each) do |example|
  saved = Rack::Attack.cache.store
  Rack::Attack.cache.store = ActiveSupport::Cache::NullStore.new
  begin
    example.run
  ensure
    Rack::Attack.cache.store = saved
  end
end
```

### Recaptcha: gate on `== true`, not truthiness

```ruby
# Wrong — config.x.enable_recaptcha is an OrderedOptions instance when not set,
# which is TRUTHY (not nil). Recaptcha leaks into dev/test.
@recaptcha_site_key = creds.dig(:recaptcha, :site_key) if Rails.application.config.x.enable_recaptcha

# Right — must compare to true literally.
@recaptcha_site_key = creds.dig(:recaptcha, :site_key) if Rails.application.config.x.enable_recaptcha == true
```

`recaptcha_verifier.rb` already does `== true`. The view-side gate must match. If it doesn't, in test the recaptcha `<script>` tag is rendered, Selenium's Chrome actually fetches Google's recaptcha API (WebMock can't intercept browser fetches), `grecaptcha` becomes globally defined, and the recaptcha Stimulus controller intercepts form submits with stuck `grecaptcha.execute()` promises — manifesting as a sign-in form that never submits.

### FactoryBot: sequences on every unique field

```ruby
# spec/factories/users.rb
FactoryBot.define do
  sequence(:email_address) { |n| "user#{n}@example.com" }

  factory :user do
    email_address { generate(:email_address) }
    password { "password" }
  end
end
```

Static `email_address { "user@example.com" }` collides whenever a single example creates more than one user. Use one shared sequence for any field referenced by multiple factories.

## `skip:` parameter vs `skip` inside body — the `before`-hook gotcha

`it("...", skip: "reason") { ... }` skips the example before any `before` hook runs — so no `before` hook side effects are left behind. `it("...") { skip "reason"; ... }` runs the example's `before` hooks first, then aborts in the body. If a `before` hook itself is unreliable (e.g. a scroll-leakage-affected `sign_in_as` from a sibling spec), use `skip:` as a parameter so the hook doesn't even run. Use the in-body `skip` only when the skip condition is example-local (e.g. depends on a runtime check).

## Mitigation ladder for long-session Chrome degradation

The "native WebDriver events stop working" family of flakes has a well-known escalation path. Here's where each strategy sits and what this project already does.

**Already in place:**

- `--no-sandbox` and `--disable-dev-shm-usage` in `spec/support/capybara.rb` — standard headless-Chrome stability options; reduces memory pressure and shared-memory-related crashes. `--disable-gpu` is sometimes recommended alongside these but is redundant with `--headless=new`, which doesn't use GPU rendering.

- `js_click_button` / `js_click` / `page.execute_script("arguments[0].click()", el)` — bypasses WebDriver's native PointerEvent dispatch (the "bypass native events" advice). We use `HTMLElement.click()` rather than `dispatchEvent(new MouseEvent(...))` because the former is a complete synthetic user gesture that handles focus and activation state, which matters for form submits and Stimulus `click` actions.

- `robust_fill_in` — same bypass for text input; `fill_in` → Selenium `send_keys` degrades in long sessions; `robust_fill_in` falls back to `el.value = x; dispatchEvent(input); dispatchEvent(change)` if the value didn't stick.

- `page.driver.quit` in `after(:each)` on heavy scroll+DOM-mutation files — the "periodic session restart" advice, targeted at files that accumulate the most internal Chrome event-dispatch state. See Problem B.

**Not currently done — escalation option if flakes return:**

The `--expose-gc` / `window.gc()` pattern (advice item 3 from the Chromium long-session guide): add `--js-flags=--expose-gc` to Chrome options and call `window.gc()` before each example to force Chrome to collect abandoned DOM nodes and dangling event listeners from SPAs. This is genuinely useful for suites that do a lot of Turbo navigation (leaving behind orphaned Turbo frames and controllers) but adds complexity:

```ruby
# spec/support/capybara.rb — only worth adding if flakes return after robust_fill_in + js_click fixes
options.add_argument("--js-flags=--expose-gc")

# spec/rails_helper.rb (or capybara.rb)
config.before(:each, type: :system) do
  page.execute_script("if (typeof window.gc === 'function') window.gc()") rescue nil
end
```

The guard (`typeof window.gc === 'function'`) makes it a no-op if the flag isn't set. Don't add this preemptively — only reach for it if the known-failing seeds start reappearing after the `robust_fill_in` + JS click fixes.

## `Capybara.reset_session!` vs `page.driver.quit` — what each actually clears

`Capybara.reset_session!` navigates to `about:blank` and deletes cookies. It does **not** restart Chrome — the subprocess keeps running with its accumulated internal event-dispatch state. Use it in `before(:all)`/`after(:all)` for cross-file protection (Problem C): clearing cookies and scroll position from preceding files is enough because most tests don't accumulate Chrome process-level state.

`page.driver.quit` terminates the Chrome subprocess. Capybara starts a fresh one on next access (Capybara 3.35+ handles `InvalidSessionIdError` on quit automatically). Use it in `after(:each)` for files whose tests do scroll + DOM injection + open components with `capture:true` window listeners (Problem B). Cost: one Chrome startup per example (~1–2s); worth it only for files that demonstrably need it.

## Debugging a new system-spec flake

If you hit a Capybara/Selenium symptom that's not in the taxonomy above, the technique that broke open the click flake was: write a `Dbg.log(tag, **kv)` helper that appends to `/tmp/dbg.log` (timestamped, per-thread, per-example) and instrument both the spec helpers and any controller actions on the path. Then run the suite a few times and grep for the failing example. The killer signal was that *no `SC#create entered` line ever appeared* for the failing click — i.e. the request never hit the server, which immediately ruled out everything server-side and forced the diagnosis to the JS-or-WebDriver layer.
