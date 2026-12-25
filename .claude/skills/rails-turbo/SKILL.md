---
name: rails-turbo
description: Build and test Turbo (Hotwire) flows in this Rails 8 + RSpec + Capybara/Selenium app. Load when writing or debugging Turbo views (`button_to`, `turbo_method`, `turbo_confirm`, `turbo_frame`, `turbo_stream`) or system specs driving Turbo (`click_button`, `fill_in`, `accept_confirm`, sign-in flakes, `have_no_field` timeouts, clicks or keypresses that silently do nothing, the Capybara Chrome driver setup, every browser spec failing with `* is not a valid URL`). Use even when the user just says "the delete button isn't working in the test" or "sign in is flaky" — those are Turbo-system-spec problems in disguise.
---

# Turbo in this app

Turbo Drive is loaded for page-cache and frame/stream navigation, but **destructive actions never depend on it**. The pattern is `button_to` everywhere, real `<form method="post">` with `_method` hidden field. Works without JS, correct semantics, what Rails 8's scaffold generator produces. The previous codebase had `link_to ... data: { turbo_method: :delete }` everywhere and it shipped a broken Sign out — that's the cautionary tale here. Always `button_to` for destructive actions; never `link_to ... data: { turbo_method: :delete }`.

This skill is a router. The depth lives in `references/`, organised by what you're doing. Pull in only the file(s) relevant to the task.

## Load when

| You're doing... | Read |
|---|---|
| Writing or modifying an ERB view, form, or `button_to` — confirms, redirects, `turbo_frame_request?`, `<dialog>` CSS and `method="dialog"` buttons, the `hidden` attribute losing to CSS, batch-form hidden-input gotchas | `references/views-and-forms.md` |
| Server-to-browser DOM mutation: `turbo_stream.*`, `broadcast_*_to`, model callbacks that broadcast, debugging "broadcast not arriving in browser" | `references/broadcasts-and-streams.md` |
| Client-side JS: Stimulus controller scope, popovers inside `<dialog>`, focus management around close, View Transition / FLIP morph animations, listening for Turbo frame events (`turbo:before-fetch-request`, `turbo:frame-load`), browsing pages inside a modal's frame with its own Back button | `references/stimulus-and-popovers.md` |
| Writing or debugging a system spec: the Chrome driver setup (including every browser spec failing with `* is not a valid URL`), clicks or typing silently ignored, real input for awkward controls (hidden radios, backdrops, sliders), `accept_confirm` with Turbo confirms, sign-in flakes, sync points, broadcast assertions, checking a broadcast actually changes an open page (two-browser specs, `Capybara.using_session`), `<dialog>` Escape | `references/system-specs.md` |
| Watching Action Cable in production: are broadcasts still being delivered, how late, how many clients connected; `SolidCable::TrimJob` lines filling the log, or `autotrim` | `references/cable-monitoring.md` |

## Wiring (only when starting fresh)

`config/importmap.rb` — the `to:` is required:

```ruby
pin "@hotwired/turbo-rails", to: "turbo.min.js"
```

Without `to: "turbo.min.js"`, importmap-rails resolves to a phantom path `@hotwired/turbo-rails.js` that's never served. The page loads, JS runs, Stimulus controllers attach — but Turbo Drive is silent. `data-turbo-method` becomes inert. Every form submission becomes a full page reload. Easy to miss because nothing errors.

`app/javascript/application.js`:

```js
import "@hotwired/turbo-rails"
import "controllers"
```

## Quick-reference: when something doesn't work

| Symptom | Likely cause | Look in |
|---|---|---|
| `data-turbo-method` link does nothing; Sign out silently fails | Turbo not loaded (importmap pin missing `to:`) | This file (wiring section) |
| `click_button` / `click_link` / `fill_in` / `send_keys` returns but nothing happens; one example per run, moving with the seed | Chrome's invisible breached-password dialog after a sign-in (possibly the previous example's); the driver must turn off `password_manager_leak_detection` | `system-specs.md` |
| `accept_confirm` times out with "Unable to find modal dialog" | The click never arrived (the row above), was made from JavaScript, or nothing asks for confirmation any more | `system-specs.md` |
| `UnknownError: ... Node with given id does not belong to the document` while waiting for something to disappear | Turbo replaced the page between two chromedriver calls; Capybara doesn't retry this error. Wait for something that appears instead | `system-specs.md` § Sign-in helpers |
| A wait after a click passes, then the next step races the response | The waited-for element was on the page before the click too | `system-specs.md` § Sync points |
| A click or fill inside a frame that loads from `src` does nothing, now and then, more often in CI or the full suite | The spec acted before `turbo:frame-load`, and a `frame-load` handler undid the action; wait for `turbo-frame#id[complete]` | `system-specs.md` § Sync points |
| `sign_in_with_form` stays on the sign-in page with the breached-password preference already set; form not waiting, password still filled, no flash | The sign-in redirected to a JSON URL that an earlier signed-out fetch saved as the return address; Turbo renders nothing for it | `system-specs.md` § A sign-in that ends on the same page |
| `find_by!` / `reload` / `count` fails right after a click in CI | DB queried before request finished | `system-specs.md` |
| `have_current_path` passes but assertion sees stale data | Redirect to same URL; page not re-rendered yet | `system-specs.md` |
| Every `sign_in_with_form` in a run fails with `expected to find link "Sign out"`, and passes on a rerun; the screenshot shows the form filled in but not submitted, with a reCAPTCHA badge saying localhost isn't supported | The reCAPTCHA site key reached the test page; gate it on `enable_recaptcha == true` | `system-specs.md` § Recaptcha |
| Turbo confirm dialog text is literal `Delete "#{name}"?` | Single-quoted Ruby string in the ERB | `views-and-forms.md` |
| After Delete on show page, URL stays on show page | `turbo_stream.remove` finds no matching DOM element | `views-and-forms.md` |
| `<dialog>` visible in normal flow before `showModal()` | `display: flex` overrides implicit `display: none` | `views-and-forms.md` |
| `<dialog>` body scrolls the page, not itself | Flex chain broken at `<form>`; missing `min-height: 0` | `views-and-forms.md` |
| An extra button in a dialog's action bar (Back, Copy) also closes the dialog | A `<button>` in `<form method="dialog">` defaults to submit; add `type="button"` | `views-and-forms.md` |
| `element.hidden = true` has no visible effect | A class sets `display`, which beats the browser's `[hidden]` rule | `views-and-forms.md` |
| A `turbo:before-fetch-request` listener runs when the user only hovers a link | Turbo 8 prefetches on hover with the same event, targeted at the link | `stimulus-and-popovers.md` |
| A spec acts on new frame content, then a `turbo:frame-load` handler undoes it | `frame-load` fires two repaints after the content appears; use `turbo:before-frame-render` | `stimulus-and-popovers.md` |
| A sort or filter the user picked inside a frame resets by itself | The frame reloaded and its Stimulus controller reconnected in its default state; keep the choice outside the frame or in `sessionStorage` | `stimulus-and-popovers.md` |
| `NoMethodError: undefined method 'dom_id'` in a controller | Pass the model directly to `turbo_stream.*` | `broadcasts-and-streams.md` |
| `NoMethodError: undefined method 'dom_id'` in a model | `include ActionView::RecordIdentifier` | `broadcasts-and-streams.md` |
| A `keydown.tab` (or `.enter`, ...) action ignores the key pressed with Shift or Ctrl | Key filters match modifiers exactly; add `keydown.shift+tab` as a second action | `stimulus-and-popovers.md` |
| Stimulus `data-action` button does nothing (controller loads fine) | `data-controller` on a sibling/descendant of the trigger | `stimulus-and-popovers.md` |
| Cross-section row move shows beige canon card under "Drafting" heading | `broadcast_replace_to` doesn't move elements; need `remove_to` + `prepend_to` | `broadcasts-and-streams.md` |
| Memoized aggregate goes stale on later broadcasts in production | Synchronous broadcast reuses the same Ruby instance | `broadcasts-and-streams.md` |
| `have_broadcasted_to([...]).from_channel(Turbo::StreamsChannel)` misses | `from_channel` applies a prefix Turbo doesn't use | `system-specs.md` |
| In production, WS subscribes but no Turbo Stream frames arrive | SolidCable listener thread died (`polling_interval: 0.5` as Float) | `broadcasts-and-streams.md` |
| Want to know delivery is still working *before* a user reports it | Nothing watches the cable after the handshake | `cable-monitoring.md` |
| Fixed popover hangs in space or closes on its own list scroll | Single "close on any scroll" instead of three-way split | `stimulus-and-popovers.md` |
| A time typed into a `datetime-local` field is saved hours off | Rails reads the bare wall-clock value in `Time.zone`; send the browser's zone and parse with `Time.find_zone` | `views-and-forms.md` |
| A form works the first time but not after a validation error | An instance variable set only in `new`; `create` renders `:new` without it | `views-and-forms.md` |
| A form gets 400 Bad Request, though a request spec of the same action passes | `form_with url:` with no `scope:` posts top-level fields; `params.expect(model: [...])` raises `ParameterMissing` | `views-and-forms.md` |
| A spec needs the page's clock at a set time, or to let a minute pass without waiting (a countdown, text rewritten each minute) | Fake the browser's clock: `install_fake_clock(at:)` before `visit`, then `advance_fake_clock(seconds)`. Timers under a second still run on the real clock | `spec/support/fake_browser_clock.rb` |
| Enter on focused card highlights text instead of opening modal | Focus on `<div>`/`<article>`, not `<button>` | `views-and-forms.md` |

## Helper code

System specs use Capybara's own `click_button`, `click_link` and `fill_in`. forty-dollar-rails ships the driver as `spec/support/capybara.rb`; the sign-in helpers go in `spec/support/system_authentication_helpers.rb` once the project has sign-in. `references/system-specs.md` shows both.
