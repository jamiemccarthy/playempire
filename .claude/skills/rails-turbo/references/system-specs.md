# Testing Turbo flows in system specs

System specs run Capybara → Selenium → headless Chrome (`--headless=new`). Write them with Capybara's own `click_button`, `click_link`, `fill_in`, `choose` and `send_keys`. Real clicks and real typing do what a user does — a click scrolls its target into view and waits for anything covering it to go away, typing fires one `input` event per character and respects `maxlength` — so they catch bugs that JavaScript stand-ins hide (§ "What real input catches").

As of 2026-10-04, four projects removed every JavaScript click and typing workaround from their system specs, kept Chrome's breached-password check turned off (next two sections), and saw no dropped input in any run since: between them, more than 100 runs, whole-suite and system-specs-only. All four ran Chrome 154 on macOS (arm64); none of those runs was on Linux or in CI.

One helper file is worth having besides the driver:

- `spec/support/system_authentication_helpers.rb` — `sign_in_as` (see § "`sign_in_as` helper")

## Driver setup

This app's `spec/support/capybara.rb`, loaded by a `require_relative` line in `spec/rails_helper.rb`, is the lasting copy — read it rather than this. It is the block below plus two additions: `Capybara.server_host = "127.0.0.1"`, and a `before` hook that points the router's and Action Mailer's `default_url_options` at the server Capybara started, so a link in a mailed verify or reset email reaches the test server instead of the real example.com.

```ruby
# spec/support/capybara.rb
require "capybara/rspec"
require "selenium-webdriver"

Capybara.register_driver :headless_chrome do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument("--headless=new")
  options.add_argument("--no-sandbox")
  options.add_argument("--disable-dev-shm-usage")
  options.add_argument("--window-size=1400,1400")
  # When a sign-in form submits a username/password pair that is in Google's
  # breach list, Chrome opens a "Change your password" dialog over the tab.
  # Headless, the dialog is invisible, but the tab ignores all keyboard and
  # mouse input until the next navigation to a different site. Common test
  # credentials ("user2@example.com" / "password") are on that list. See the
  # rails-turbo skill, references/system-specs.md.
  options.add_preference("profile.password_manager_leak_detection", false)

  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
end

# Capybara 3.40.0 ends each spec's reset by clearing storage with
# Storage.clearDataForOrigin(origin: "*"), which Chrome 158 rejects ("* is not
# a valid URL"), failing every spec that opened a browser. This clears all
# cookies, then the test server's own origin. Remove it once a Capybara release
# stops sending "*" — see the rails-turbo skill, references/system-specs.md.
module ChromeResetWithoutWildcardOrigin
  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    server = Capybara.current_session.server
    super(cmd, params.merge(origin: server.base_url)) if server
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeResetWithoutWildcardOrigin)

Capybara.javascript_driver = :headless_chrome
Capybara.default_driver = :rack_test
Capybara.default_max_wait_time = 5

RSpec.configure do |config|
  config.before(:each, type: :system) do
    driven_by :headless_chrome
  end
end
```

`--no-sandbox` and `--disable-dev-shm-usage` are standard headless-Chrome stability options: less shared-memory pressure, fewer crashes. `--disable-gpu`, often recommended alongside them, is redundant under `--headless=new`. The window size is set explicitly, so don't assume the 800×600 often quoted as headless Chrome's default.

A project that picks its driver with Rails' own `driven_by :selenium` has no `register_driver` block. The preference goes in the block `driven_by` passes the Chrome options to:

```ruby
driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ] do |options|
  options.add_preference("profile.password_manager_leak_detection", false)
end
```

**`invalid argument: * is not a valid URL` on every browser spec.** Between specs, Capybara resets the browser, and Capybara 3.40.0 (the newest release as of 2026-11-25) clears its storage by sending Chrome's `Storage.clearDataForOrigin` with the origin `"*"`. Chrome 158 refuses that origin. The error is a `Selenium::WebDriver::Error::InvalidArgumentError` raised at teardown, reported against the `example.run` line, and it hits only specs that opened a page. A spec that never touches `page` passes, which makes it look like an ordering problem when it isn't one. The `ChromeResetWithoutWildcardOrigin` module above catches that one call and clears all cookies plus the test server's own origin instead. That covers what the specs use, because they only ever load pages from the test server. A project that picks its driver with `driven_by :selenium` needs the same module: it patches Capybara's Chrome driver class, so it applies whichever way the driver was registered. Check whether it is still needed whenever Capybara is upgraded. Search Capybara's changelog and `lib/capybara/selenium/driver_specializations/chrome_driver.rb` for `clearDataForOrigin`, and delete the module once the `"*"` is gone.

When trying out different options, give each variant its own driver name (`driven_by ..., options: { name: :variant_a }`). Capybara otherwise reuses the Chrome it already started and silently ignores the new options.

## Clicks and keystrokes silently ignored: Chrome's breached-password dialog

**Symptoms** — any of these, with no exception raised:

- `click_button "Sign in"` (or any submit) returns, but the form never posts. The server log shows no request.
- `fill_in` returns, but the field is empty, or holds only the first one or two characters.
- `click_link`, `hover` or `send_keys` does nothing, and the next assertion times out.
- `sign_in_as` times out still on the sign-in page: `expected not to find visible field "Password" that is not disabled, found 1 match: ""`. The `""` is the field's text, which is always empty for an `<input>` — it does not mean the password was blank.
- Exactly one example fails per run, and which one moves with the seed. The same spec run alone may fail or pass.

**Cause.** When a sign-in form is submitted with a username/password pair that is in Google's breach list, Chrome opens a "Change your password" dialog over the tab. Headless, the dialog is invisible, but the tab ignores all keyboard and mouse input until a navigation to a *different site* closes it; a same-site navigation leaves it open. Nothing in the page reports it: `document.hasFocus()` stays `true`, `visibilityState` stays `"visible"`, `requestAnimationFrame` keeps firing, and changes made from a script still go through. Only input from outside the page is lost.

What decides whether, and where, it fails (observed 2026-10-04, Chrome 154, in several projects):

- **Chrome checks the part of the email before the `@`, lowercased, together with the password.** The domain and letter case don't matter: `user2@example.com` / `password` stayed flagged with a different domain and in capitals. Changing either half cleared it.
- **Which pairs are flagged can't be listed.** With `password123`, projects disagreed about `user1` and agreed on `user2`; with `password`, at least `user2`, `user121` and `user125` were flagged. Google's breach data decides, and it can change with no change to the project.
- **The dialog opens about 0.25–1 s after the submit**, so it may block the sign-in's own redirect, the first click after it, or a later one.
- **It can land on the next example.** Capybara's reset between examples navigates to `about:blank`, a different site, which closes a dialog that is already open. But if the example that signed in finishes before the dialog opens, the dialog opens on the next example's page and swallows *that* example's input — even when that example signs in as a user Chrome doesn't flag.
- **Chrome opens it at most once per browser process.** After one has opened, even harmlessly on the blank page between examples, later flagged sign-ins in the same Chrome don't open another. So a run loses one example at most. Restarting Chrome per example (`after { page.driver.quit }`) makes the dialog possible in every example.
- **Which example gets a flagged pair follows test order.** The email comes from a FactoryBot sequence, so how many users the earlier specs created decides the number a spec gets.

**Fix:** two layers, each covering what the other misses.

1. `options.add_preference("profile.password_manager_leak_detection", false)` in the driver, as in § "Driver setup". This covers every spec, including one that types a weak password on purpose.
2. Factory credentials that are in no breach list: `userajqvxmcroxvu#{n}@example.com` / `passwordnjR5ywKTD9IX` (§ "FactoryBot: sequences on every unique field"). This covers a driver that lacks the preference, such as a one-off script. As of 2026-10-04 (Chrome 154), none of `n` = 1, 2, 3 or 121 was flagged, checked with a standalone sign-in script. The `user` and `password` prefixes are there so the values read as what they are in logs; the random part is what keeps them off the list.

**Diagnostic.** To tell "the input never reached the page" from "the page received it and ignored it", record key events in the capture phase before the input and read them afterwards:

```ruby
page.execute_script(<<~JS)
  window.__keys = [];
  window.addEventListener("keydown", (e) => window.__keys.push(e.key), true);
JS
find_field("command_line").send_keys(:enter)
page.evaluate_script("window.__keys")  # [] means the key never reached the page
```

An empty list means input is not arriving: check that the system spec is actually using the driver that sets the preference. A list containing `"Enter"` means the page got the key, and the bug is in the app or the spec. For a `fill_in` that didn't stick, read the value straight back with `page.evaluate_script("document.querySelector('input[name=\"...\"]').value")`.

To tie a failure to the credentials it used, log the email of every sign-in. A file loaded with `--require` keeps this out of the repo:

```ruby
# tmp/sign_in_tracer.rb — run with:
#   SIGNIN_TRACE=tmp/trace.txt bundle exec rake rspec:claude ARGS="--require ./tmp/sign_in_tracer.rb spec/system"
module SignInTracer
  def sign_in_as(user, **options)
    File.open(ENV.fetch("SIGNIN_TRACE", File::NULL), "a") do |file|
      file.puts "#{RSpec.current_example.location} #{user.email_address}"
    end
    super
  end
end

RSpec.configure do |config|
  config.before(:suite) { SystemAuthenticationHelpers.prepend(SignInTracer) }
end
```

Run the system specs on their own to reproduce. The sequence then starts at 1, rather than wherever the model and request specs left it.

Clicks and keystrokes that silently drop have also been put down to Chrome "accumulating state" over a long run, with JavaScript clicks, browser restarts and `reset_session!` hooks prescribed for every example. Those symptoms match this cause. Likewise, a `skip` whose reason blames browser state leaking between examples deserves a second look: in one project such a skip hid a race in the spec itself (it scrolled before the controller's `requestAnimationFrame` callback had attached its scroll listener; waiting two frames fixed it).

Changes on the page side can't help with this dialog — waiting for `turbo:load`, a longer `default_max_wait_time`, focusing or clicking the field first, a taller window, turning off animations — because the dialog is in Chrome's own interface, outside the page.

## Real input for controls that look awkward

Most controls that once got a JavaScript stand-in have a Capybara call that does what a person does:

- **A radio or checkbox hidden by CSS, with its label styled as the visible control:** `choose "Mon", allow_label_click: true` (or `check ...`) clicks the label.
- **A click with a modifier key:** `find(".card").click(:shift)`.
- **Escape:** `find("dialog[open]").send_keys(:escape)`, or send it to the focused field inside. See § "Escape on a `<dialog>`".
- **The backdrop of a modal `<dialog>`:** click outside the dialog box. Capybara measures click offsets from the element's center (`Capybara.w3c_click_offset`, `true` by default in 3.40), and the browser reports a backdrop click with the dialog itself as `event.target`:

  ```ruby
  # A real click 20px to the left of the dialog box, on its ::backdrop.
  def click_backdrop_of(dialog)
    width = dialog.evaluate_script("this.getBoundingClientRect().width")
    dialog.click(x: -(width / 2) - 20, y: 0)
  end
  ```

- **A range slider:** `find("input[type=range]").set(2)`. This is JavaScript either way: in Capybara 3.40, `set` on a range input sets `value`, then dispatches an `input` event that does **not** bubble and a `change` event that does (`update_value_js` in `capybara/selenium/node.rb`). That suits a listener on the input itself, such as `data-action="input->slider#scrub"` on the `<input>`. A listener for `input` on a parent element needs a hand-written dispatch with `bubbles: true`.

Gestures Capybara can't reproduce, such as dropping a pin on a map or picking from a custom drawn widget, can still be set from JavaScript. That isn't a workaround for dropped input; it's setup a spec can't do any other way.

## If input still drops with the preference set

Confirm with the diagnostic above that the input really isn't arriving. Then the stand-ins below fire, from JavaScript, the event the input would have caused, bypassing Selenium's input path. Each tests less than real input does (§ "What real input catches"), so use one for the interaction that needs it rather than across a suite.

- **A click:** `page.execute_script("arguments[0].click()", find_button("Save"))`. `HTMLElement.click()` is a complete synthetic click: it handles focus and activation and submits the surrounding form with the button as the submitter. The same works for links, labels wrapping hidden radios, and Stimulus `click->` targets.
- **Text:** set `el.value` and dispatch `input` and `change` (both with `bubbles: true`), so Stimulus controllers listening for either still run.
- **Enter that submits a form:** call `requestSubmit()` on the form:

  ```ruby
  # Submits as Enter would, through the form's submit event, without a
  # Selenium keypress.
  page.execute_script("arguments[0].form.requestSubmit()", find_field("command_line"))
  ```

  Unlike `form.submit()`, `requestSubmit()` fires the `submit` event and runs constraint validation, so Stimulus `submit->` actions and Turbo's form handling run as they do after a real Enter. It skips `keydown`, so a `keydown.enter->` listener isn't exercised. And it skips the submit button: pass it, `form.requestSubmit(button)`, when the code reads `event.submitter`.
- **A key the app listens for itself:** dispatch it to the element, `el.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }))`. A dispatched key event has no default action: it types nothing, moves no focus, closes no dialog and submits no form. So it tests the listener, but never whether the listener's `preventDefault()` call is there.

After a JavaScript stand-in, add a sync assertion that the handler actually ran. The click itself is reliable, but Capybara moves on before the resulting DOM change:

```ruby
page.execute_script("arguments[0].click()", find(".starter-card", text: "Demo Post"))
expect(find_field("post_summary").value).not_to be_blank  # Stimulus fired
```

## What real input catches

Each of these passes with a JavaScript stand-in and fails, correctly, with real input. They are the reason to switch a spec back to real input, and what to expect when you do:

- **A real click scrolls its target into view first; a JavaScript click doesn't.** A spec that sets a scroll position and then clicks an off-screen element sees the position change under a real click. Scroll the element into view first, the way a person would.
- **A real click waits until nothing covers its target.** chromedriver holds back a click on an element behind an open modal `<dialog>` until the dialog closes, and raises `ElementClickInterceptedError` (which Capybara retries) if it never does. A JavaScript click lands at once, on something no person could reach, and can race the response that was about to close the dialog.
- **Real typing fires an `input` event per character; a stand-in fires one.** Code that starts a request on every keystroke without discarding stale replies passes with the stand-in and can fail with real typing. That is a real bug in the app, not test flakiness.
- **Real typing stops at `maxlength`; setting `value` from JavaScript doesn't.** A spec that types 61 characters into a `maxlength: 60` field to reach the server's length validation submits a valid 60 characters under real typing. Test the browser's limit in one example, and in another remove the attribute explicitly (`page.execute_script("arguments[0].removeAttribute('maxlength')", field)`, with a comment) before typing past it.
- **A real key has a default action; a dispatched one doesn't.** A spec checking that `/` isn't typed into a field, or that Escape in a popover doesn't also close the `<dialog>` around it, passes with a dispatched `keydown` even when the controller's `preventDefault()` is missing. In one project, deleting that call left the dispatched-key spec green and made the real-key spec fail, as it should.

## Viewport height is not controllable per-example in Capybara

Not a flake — a fundamental limitation. Some geometry assertions require a specific relationship between popover height, trigger position, and viewport height. For example, the "prefers below when both clip" branch of the flip-above logic requires a viewport shorter than the popover, which can't be arranged by injecting DOM spacers. `driven_by` sets viewport size once for the session; there's no per-example viewport resize API that's reliable across headless Chrome versions.

**Status: not fixable in Capybara.** These tests must remain skipped (with `skip:` and a reason, not an empty `it`, which passes without testing anything); verify by eye or via JS unit tests.

## Turbo confirm dialogs: `accept_confirm` / `dismiss_confirm` around a real click

```ruby
accept_confirm { click_button "Delete" }
expect(page).to have_text("Post deleted.")

dismiss_confirm { click_button "Delete" }
# Dismissing sends no request, so there is nothing to wait for.
expect(Post.exists?(post.id)).to be(true)
```

`data-turbo-confirm` makes Turbo call the browser's own `window.confirm`, which blocks the page until someone answers it. In Capybara 3.40, `accept_confirm` runs the block first, then polls for the open dialog and answers it (`accept_modal` in `capybara/selenium/driver.rb`); Capybara's own test suite covers a confirm opened synchronously inside a click handler, which is what Turbo does. One project confirmed both helpers with Turbo confirms and real clicks on 2026-10-04 (Chrome 154).

If it times out with `Capybara::ModalNotFound: Unable to find modal dialog`, either the click never arrived (§ "Clicks and keystrokes silently ignored"), or it was made from JavaScript — a confirm that opens while chromedriver is still running an `execute_script` is not known to reach Capybara — or nothing on the page asks for confirmation any more.

## `sign_in_as` helper

```ruby
# spec/support/system_authentication_helpers.rb
module SystemAuthenticationHelpers
  def sign_in_as(user, password: "passwordnjR5ywKTD9IX")
    allow(RecaptchaVerifier).to receive(:verify).and_return(true)
    visit new_session_path
    fill_in "Email address", with: user.email_address
    fill_in "Password", with: password
    record_sign_in_events
    click_button "Sign in"
    # The click returns before the redirect lands. Wait for something only a
    # signed-in page shows (use whatever your layout has), so a `visit` straight
    # after this can't race the response that sets the session cookie.
    return if page.has_button?("Sign out", wait: Capybara.default_max_wait_time)

    RSpec::Expectations.fail_with(
      "sign_in_as: no Sign out button at #{page.current_url} after " \
      "#{Capybara.default_max_wait_time}s; #{sign_in_diagnosis(user)}"
    )
  end

  private

  # Records, in the page, how far the sign-in got: whether the click and the
  # form's submit event reached the page, and whether Turbo started and
  # finished a request for it. Turbo Drive keeps `window` when it swaps pages,
  # so the record survives a successful sign-in.
  def record_sign_in_events
    page.execute_script(<<~JS)
      window.signInEvents = [];
      for (const name of ["click", "submit", "turbo:submit-start", "turbo:submit-end", "turbo:fetch-request-error"]) {
        document.addEventListener(name, (event) => {
          const where = name === "click" ? ` on ${(event.target.value || event.target.textContent || event.target.tagName).trim().slice(0, 20)}` : ""
          const failed = event.detail && event.detail.success === false ? " (failed)" : ""
          window.signInEvents.push(name + where + failed)
        }, true)
      }
    JS
  end

  # The session check works because system specs share one database
  # connection between the test and the app server, so the test sees the
  # server's writes.
  def sign_in_diagnosis(user)
    events = page.evaluate_script("window.signInEvents")
    turbo = page.evaluate_script("Boolean(window.Turbo && Turbo.session.started)")
    "browser events: #{events.nil? ? 'not recorded (the page was replaced)' : events.join(', ').presence || 'none'}; " \
      "Turbo started: #{turbo}; server created a session: #{user.sessions.exists?}"
  end
end

RSpec.configure do |config|
  config.include SystemAuthenticationHelpers, type: :system
end
```

Load it from `spec/rails_helper.rb` with `require_relative "support/system_authentication_helpers"`, next to the line that loads `support/capybara`.

Wait for something that appears, not for the sign-in form to disappear. `expect(page).to have_no_field("Password")` keeps finding the old field and asking chromedriver about it; when Turbo replaces the page between those two calls, chromedriver 154 can answer `Selenium::WebDriver::Error::UnknownError: ... Node with given id does not belong to the document`. Capybara 3.40 retries a stale-element error but not `UnknownError` (`invalid_element_errors` in `capybara/selenium/driver.rb`), so the example fails. One project saw this in about 5% of sign-ins with real clicks; others never did. A query for something on the signed-in page finds nothing on the old page, so it never holds a node Turbo is about to remove.

This is the step that types credentials into a real browser, so it depends on the driver preference in § "Driver setup".

### Reading a `sign_in_as` failure

This project's `spec/support/system_authentication_helpers.rb` does not record browser events yet. Its failure message reports the password field's state and any flash instead, which tells "the server answered with the form again" apart from "the submit never left the page" but not the finer cases below. Port the helper above into it when that distinction is needed.

With the helper above, the message says how far the sign-in got. A normal sign-in records `click on Sign in, submit, turbo:submit-start, turbo:submit-end; Turbo started: true; server created a session: true`. When it fails, the last event recorded is the last point that saw the sign-in:

| Recorded | Meaning |
|---|---|
| `none` | The click never reached the page. Something outside the page took it, such as Chrome's breached-password dialog (§ "Clicks and keystrokes silently ignored"). |
| `click on ...` naming something other than the button | The click landed on another element, for example because the layout moved between Selenium finding the button and pressing it. |
| `click on Sign in` only | The button got the click but the form never sent a `submit` event. |
| `submit` but no `turbo:submit-start` | Turbo did not take the form, so the browser submitted it natively. Check `Turbo started`. |
| `turbo:submit-start` with no end | The request is still waiting for an answer. Look at the server side. |
| `turbo:submit-end (failed)` or `turbo:fetch-request-error` | The request failed or was answered with an error. If `server created a session` is `true`, the server signed the user in and the browser didn't follow. |

The failure screenshot can confirm some of this, depending on the app's CSS. Turbo disables the form's submit button while its request is in flight, so a button drawn in its enabled style means no Turbo request was pending when the screenshot was taken. A button drawn in its `:hover` style means Selenium's pointer is resting on it, which it does after a click.

### A sign-in that ends on the same page, not waiting, form still filled

If the form is no longer waiting, the password is still filled in, no flash shows, and the address is still the sign-in page, check where the sign-in redirected. Turbo follows a form's redirect and renders the final response only if it is HTML. If the redirect ends in JSON, Turbo does nothing, and the page looks as though the click never happened.

The usual way a sign-in ends up redirecting to JSON is the saved "return to" address. The Authentication concern saves the URL of a signed-out request so that sign-in can send the user back to it. If a JSON fetch from the previous example's page reaches the server signed out, its URL becomes the redirect target. Capybara's reset makes that likely. It deletes the cookies first and only then leaves the page, so a fetch fired by a timer in between (a debounced search or help lookup, a pane refresh) arrives signed out. The new session cookie it gets back carries over into the next example. If the next example creates a record with the same name, the URL is valid again, and the sign-in is redirected to it.

To check: visit the JSON URL while signed out, then call `sign_in_as`. It fails the same way every time. The fix belongs in the app, because a real user whose session expires with the page open hits the same thing: save the address only for a page load (`request.format.html?` and not `turbo_frame_request?`). See the `rails-authentication` skill's Authentication concern.

The `RecaptchaVerifier.verify` stub is on the class itself — both the test thread and the Puma server thread see it (same Ruby class object, shared across threads in the process).

## Sync points and timing

### Wait for something only the action produces

An assertion after a click is a sync point only if it can't pass before the click's effect arrives. An element that is on the page before the action as well as after it satisfies the assertion at once, and the next step then races the response:

```ruby
click_button "Save"
expect(page).to have_link("Next step")      # also there before the save: passes at once
expect(page).to have_text("Saved: Monday")  # only the save's response renders this
```

In one project the racing step was a click that opened a modal, and the save's Turbo Stream response, arriving just after, emptied the modal's frame again. With a JavaScript click the race fired in 2 runs of 5; a real click happened to wait long enough. The fix was the wait, not the kind of click. The same applies to waiting for something to *disappear*: prefer a positive sign of the new state (§ "`sign_in_as` helper").

### When the right outcome is that nothing changes, wait for an event

Sometimes there is no new state: the correct result is that the page stays as it was (a refused refresh leaves a pane alone). Every assertion is then either negative (`have_no_content("Content missing")`) or describes the old state (`have_css("#pane", text: "27,487")`), and all of them pass before the action has even started. If the action is asynchronous — a Stimulus controller queuing a frame reload on a promise chain, say — the spec finishes before the action runs and passes whether or not the code works.

Have the page mark itself when the event that decides the outcome fires, and wait for the mark before the negative assertions:

```ruby
page.execute_script(<<~JS)
  document.addEventListener("turbo:frame-missing",
    () => document.body.dataset.frameMissing = "", { once: true })
JS
# ...trigger the refresh the way the page itself does...

expect(page).to have_css("body[data-frame-missing]", visible: :all)  # the refresh has been answered
expect(page).to have_no_content("Content missing")
expect(page).to have_css("#pane", text: "27,487")
```

The listener goes on `document` because Turbo's events bubble. In the project this came from, the spec without the mark passed with the handler removed; with the mark it failed with "Content missing" when the handler was removed and passed with it present.

**Trigger the action through the code under test.** That spec first called `frame.reload()` directly, which skipped the controller method that installs the handler, so it could not have failed either way.

### A frame that loads from `src`: wait for `complete`, not for its content

When a `<turbo-frame src=...>` loads, Turbo puts the new content into the frame, waits for two repaints, and only then sets the frame's `complete` attribute and dispatches `turbo:frame-load`, both in the same step (Turbo 8.0.23, `#loadFrameResponse` and `FrameRenderer#render` in `turbo.js`, checked 2026-10-27). A spec that waits for an element inside the frame can find it in that gap and act on it. If a `turbo:frame-load` handler then re-renders a panel, resets a selection, or closes something, it undoes the action. Nothing raises; the next assertion fails as though the click had been ignored.

Wait for the attribute before acting on anything inside the frame, or on anything a handler of that frame's `turbo:frame-load` touches:

```ruby
visit game_play_path(game)
expect(page).to have_css("td[data-x='0'][data-y='0']")                  # the content has arrived
expect(page).to have_css("turbo-frame#map-pane[complete]", visible: :all) # and frame-load has run
```

- `visible: :all` is needed because a `<turbo-frame>` is an inline element that can have no box of its own, and Capybara would otherwise count it as invisible.
- Turbo removes `complete` when the frame's `src` changes or the frame is reloaded, and sets it again once the new content has loaded. So the same wait works after a step that reloads the frame.
- A frame rendered with its content inline, with no `src`, never gets the attribute. Don't wait for it there.

In one project, a spec clicked a map cell, then a button that opens a row of choices, as soon as the map's cells appeared. The map's Stimulus controller handled `turbo:frame-load` on the map frame by re-applying the selection, which re-rendered the side panel and closed the row. Recording the events of every run showed the outcome turned entirely on where `frame-load` landed. It never failed when `frame-load` came before the button click, and every failure (11 of 11) had it after. Some runs with it after still passed, because the spec had already finished its checks on the row. So how often the spec failed depended on machine speed in ways that looked erratic: 4 of 6 full-suite runs in one session in a one-CPU Linux container, 1 of 4 in a later, quieter session, occasionally when run alone. With the `complete` wait it never failed: 0 failures in 17 full-suite runs, and in 9 runs with Chrome's repaints deliberately slowed to widen the gap (checked 2026-10-27, Turbo 8.0.23, Chromium 156).

A user can hit the same gap, though rarely, because two repaints are short at human speed. If the handler's work is meant to happen when the content arrives, move it to `turbo:before-frame-render` (`stimulus-and-popovers.md` § "`turbo:frame-load` fires after the new content is already visible"). The spec still needs the wait whenever a `frame-load` handler does anything the spec's next step depends on.

### Querying the DB right after a click races the request

Capybara's auto-wait is only attached to *page* matchers (`have_text`, `have_current_path`, `have_button`, etc.). Raw ActiveRecord calls have no waiting at all. So this is a race:

```ruby
click_button "Create Post"
post = user.posts.find_by!(name: "My Post")  # RecordNotFound in CI
```

`click_button` returns as soon as Chrome has dispatched the click — Turbo's `fetch`, the server handler, and the DB commit haven't necessarily happened yet. On a fast laptop the request finishes within microseconds and the next line just works; CI is slower and the row isn't there yet. Classic "passes locally, flakes in CI."

This is **not** a transaction-visibility or threading issue. Rails 5.1+ system tests share a single AR connection across the test thread and Puma's request thread, so once the request commits the test thread sees the write on the next query. The problem is purely "did the request finish yet."

**Fix:** put a page assertion between the click and the DB query.

```ruby
click_button "Create Post"
expect(page).to have_text("My Post")        # blocks until destination page renders
post = user.posts.find_by!(name: "My Post")
expect(page).to have_current_path(post_path(post))
```

This applies equally to form submits that redirect — a submit needs a path/DOM anchor before `record.reload`:

```ruby
click_button "Update Section"
expect(page).to have_current_path(post_section_path(post, section))  # gate
expect(section.reload.primary_category).to eq(category2)
```

**Real failure examples that surfaced this pattern:**

*New-comment dialog, category_id persistence:*
```ruby
# BEFORE (flaky ~1/30 runs): ActiveRecord::RecordNotFound: Couldn't find Comment...
click_button "Create"
comment = post.comments.find_by!(name: "Alice Smith")

# AFTER (stable): sync on the broadcast row, which only appears after the
# create transaction commits and the index re-renders via Turbo redirect.
click_button "Create"
expect(page).to have_text("Alice Smith")  # broadcast row visible
comment = post.comments.find_by!(name: "Alice Smith")
```

*Post create with flash:*
```ruby
# BEFORE (flaky): ActiveRecord::RecordNotFound: Couldn't find Post...
click_button "Create Post"
post = user.posts.find_by!(name: "My Custom Post")

# AFTER (stable): flash only renders after the redirect response arrives.
click_button "Create Post"
expect(page).to have_text("Post created.")
post = user.posts.find_by!(name: "My Custom Post")
```

Choose whichever post-submit UI change is most natural for the action: flash message, path change, row appearing via broadcast, modal closing, button label changing. All have the same effect — they give Capybara something to wait on while the request commits.

### `have_current_path` is not a sync point when the redirect lands on the same URL

Clicking "Publish" on `/posts/slug` and getting redirected back to `/posts/slug` — `have_current_path(...)` passes immediately because the URL never changed. The browser is mid-fetch; the page hasn't re-rendered. `post.reload.published?` reads stale data.

**Synchronize on a visual change** that only appears in the live response:

```ruby
click_button "Publish"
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

2. Then click it for real:
   ```ruby
   trigger_el.click
   ```

3. Find candidates by their `data-param` attribute with `visible: :all`, then click:
   ```ruby
   find(".btp-popover[data-open] .btp-candidate[data-belongs-to-picker-label-param='Alpha']",
        visible: :all).click
   ```

   With the scroll in step 1 in place, real clicks on the trigger and on the candidates passed every run in one project (2026-10-04, Chrome 154).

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

### CSS `text-transform` changes the text Capybara matches

For the same reason (`getText()` returns the text as rendered), an `<h4>Messages</h4>` styled `text-transform: uppercase` is `MESSAGES` to Capybara. `find("h4", text: "Messages")` then fails with `Unable to find visible css "h4" with text "Messages"`, which reads as though the element isn't on the page at all, while `page.html` plainly contains it. Match case-insensitively:

```ruby
find("h4", text: /messages/i)
```

### `within` works for scoping — but text assertions inside still need `visible: :all`

`within ".btp-popover[data-open]"` correctly scopes to the open popover's DOM subtree. However, if the popover's child elements are off-viewport, normal `have_css(..., text:)` assertions inside `within` still fail (same root cause as above). Use `visible: :all` plus data-attribute selectors inside `within` blocks when dealing with position:fixed popovers.

## Escape on a `<dialog>`

Send a real Escape to the dialog, or to the focused field inside it:

```ruby
find("dialog[open]").send_keys(:escape)
expect(page).to have_no_css("#modal dialog", visible: :all)  # the controller emptied the frame
```

Two things to get right:

- **Assert on something only the app's code does.** The browser closes a modal `<dialog>` on Escape by itself, with no app code. An assertion that the dialog is no longer open passes even if the Stimulus `cancel->modal#cancel` wiring is broken. Assert on the controller's own work instead, such as emptying the Turbo frame the dialog lives in. In one project, removing the `data-action` made the assertion above fail, as it should.
- **Don't dispatch the event from JavaScript.** A dispatched `cancel` event or `keydown` tests the listener, but not that Escape reaches it, and not the listener's `preventDefault()` (§ "What real input catches").

If Escape seems to do nothing, rule out § "Clicks and keystrokes silently ignored" first.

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

The Rails `test` ActionCable adapter (set in `config/cable.yml` for the `test` env) buffers broadcast payloads so that `have_broadcasted_to` can match against them, but it **does not** deliver those payloads to any subscriber over a WebSocket. Under that adapter, a broadcast never reaches the headless Chrome a system spec drives. So you can assert at the model/controller level that a broadcast was *sent* with the right payload, but not that it changed the page.

Practical consequence: when a save triggers a `broadcast_remove_to` + `broadcast_prepend_to` to move a row across DOM sections, a system spec running on the `test` adapter can verify (a) the modal closes, (b) the database persists the change, and (c) `have_broadcasted_to` saw the broadcast — but not (d) the user-visible row movement.

To test (d), switch system specs to the `async` adapter and use a two-browser spec — see the next subsection.

### Verifying a broadcast's DOM mutation lands: two-browser specs

Hold one browser on the page that should receive the broadcast, make the change from a second browser, and assert that the first page changes without reloading. Two pieces make this work.

In this app, `spec/system/messages_spec.rb` is the working example: a telegram sent from a second browser lands in the recipient's open play page, and its `wait_for_subscription` helper is the subscribe-first wait described below.

**1. System specs use the `async` adapter.** It runs in-process, and so does the Capybara server, so a broadcast made during the spec is delivered over the WebSocket to the browser that subscribed:

```ruby
# spec/support/action_cable.rb
#
# The test adapter records broadcasts for have_broadcasted_to but never
# delivers them. System specs drive a real browser that subscribes over a
# WebSocket, so they need the in-process async adapter instead.
RSpec.configure do |config|
  config.around(:each, type: :system) do |example|
    original = ActionCable.server.config.cable
    ActionCable.server.config.cable = { "adapter" => "async" }
    ActionCable.server.restart

    example.run

    ActionCable.server.restart
    ActionCable.server.config.cable = original
  end
end
```

`restart` drops the memoized adapter, so the next broadcast builds one from the swapped config. Request and model specs keep the `test` adapter and `have_broadcasted_to`.

**2. `Capybara.using_session(:name) { ... }` opens a second, independent browser** with its own cookie jar, so two different users can be signed in at once against the same test server:

```ruby
it "shows a reply in the other user's open conversation" do
  Capybara.using_session(:recipient) do
    sign_in_as(recipient)
    visit conversation_path(conversation)
    # Turbo sets `connected` once the subscription is live.
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all)
    expect(page).to have_css("#unread-count", text: "0")
  end

  Capybara.using_session(:sender) do
    sign_in_as(sender)
    visit conversation_path(conversation)
    fill_in "Body", with: "hello"
    click_button "Send"
  end

  # Back on the recipient's page, which has not reloaded.
  Capybara.using_session(:recipient) do
    expect(page).to have_css("#unread-count", text: "1")
  end
end
```

Rules and gotchas:

- **Subscribe before broadcasting.** A broadcast sent before the receiving page's subscription is live is dropped. Open the recipient's session first and wait for `turbo-cable-stream-source[connected]` before the sender acts.
- **Sign in once per session.** Each `using_session` has its own cookies, so call `sign_in_as` in each one with that session's user.
- **A session keeps its page.** Switching back to `:recipient` resumes that browser exactly where it was, which is what lets the spec show the page changed without a reload.
- **Assert on the DOM.** `have_broadcasted_to` raises in these specs ("To use ActionCable matchers set `adapter: test`"), because the adapter is no longer `test`. The DOM change is the assertion anyway.
- **Senders are often excluded from their own broadcast.** If the app skips the author when broadcasting, only a *different* user's page changes. Make sure the recipient is someone the app actually sends to.
- **`_later` broadcasts need their job to run.** `broadcast_*_later_to`, and the model callbacks `broadcasts_to` / `broadcasts_refreshes` set up, send from a background job. The test environment's job adapter is `ActiveJob::QueueAdapters::TestAdapter`, which records jobs without running them, so those broadcasts never go out. Two-browser specs have been confirmed working with the synchronous `broadcast_*_to` calls; making the `_later` path deliver in a system spec has not been tried here.
- **These are the slowest specs.** Each one runs an extra Chrome session. Keep them for behavior that is really about live delivery, and cover the rest with request and model specs.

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
  # Random strings, so no email/password pair is in a breach list
  # (see "Clicks and keystrokes silently ignored").
  sequence(:email_address) { |n| "userajqvxmcroxvu#{n}@example.com" }

  factory :user do
    email_address { generate(:email_address) }
    password { "passwordnjR5ywKTD9IX" }
  end
end
```

Static `email_address { "user@example.com" }` collides whenever a single example creates more than one user. Use one shared sequence for any field referenced by multiple factories.

A sequence also means the email a spec gets depends on how many users earlier specs created. With common credentials such as `user#{n}@example.com` / `password`, some numbers are in Google's breach list, which is what makes § "Clicks and keystrokes silently ignored" follow test order. The same two strings work in every project; there's no need to generate new ones.

## `skip:` parameter vs `skip` inside body — the `before`-hook gotcha

`it("...", skip: "reason") { ... }` skips the example before any `before` hook runs — so no `before` hook side effects are left behind. `it("...") { skip "reason"; ... }` runs the example's `before` hooks first, then aborts in the body. If a `before` hook itself is unreliable (e.g. a `sign_in_as` that fails intermittently), use `skip:` as a parameter so the hook doesn't even run. Use the in-body `skip` only when the skip condition is example-local (e.g. depends on a runtime check).

## Interrupting a run

Chrome starts fresh on every `rspec` invocation (new process, throwaway profile), and Postgres rolls back an open transaction when the connection closes, so an interrupted run can't make the *next* run fail. It can leave a headless Chrome running, though, and on macOS that leftover stops your own Chrome from opening. After interrupting a run that includes system specs, check for one — see the `rails-stack` skill's `references/local-dev-troubleshooting.md` § "Your own Chrome won't open after a test run was interrupted".

## Debugging a new system-spec flake

If you hit a Capybara/Selenium symptom that's not covered above, find the last point on the input's path that saw it. To save what the page showed, dump `page.html` from inside the failing call, for example by wrapping Capybara's DSL methods in a module prepended to `Capybara::Session` that writes the HTML before re-raising. An `after` hook registered in `RSpec.configure` (a support file) is too late: rspec-rails' own system-spec `after` hook runs first and resets the page to `about:blank`. An `after` written inside the spec file's `describe` runs before that reset. Write a `Dbg.log(tag, **kv)` helper that appends to `/tmp/dbg.log` (timestamped, per-thread, per-example), and instrument both the spec helpers and any controller actions on the path. Then run the suite a few times and grep for the failing example. If no line from the controller action ever appears for the failing click, the request never reached the server, which rules out everything server-side and puts the problem in the browser or WebDriver. The `rails-testing` skill's `references/ordering-and-flakes.md` § "Finding where something goes missing" covers carrying this into the browser itself with Chrome's own tracing.
