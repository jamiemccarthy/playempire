---
name: rails-turbo
description: Build and test Turbo (Hotwire) flows in this Rails 8 + RSpec + Capybara/Selenium app. Load when writing or debugging Turbo views (`button_to`, `turbo_method`, `turbo_confirm`, `turbo_frame`, `turbo_stream`) or system specs driving Turbo (`click_button`, `accept_confirm`, sign-in flakes, `have_no_field` timeouts). Use even when the user just says "the delete button isn't working in the test" or "sign in is flaky" — those are Turbo-system-spec problems in disguise.
---

# Turbo in this app

Turbo Drive is loaded for page-cache and frame/stream navigation, but **destructive actions never depend on it**. The pattern is `button_to` everywhere, real `<form method="post">` with `_method` hidden field. Works without JS, correct semantics, what Rails 8's scaffold generator produces. The previous codebase had `link_to ... data: { turbo_method: :delete }` everywhere and it shipped a broken Sign out — that's the cautionary tale here. Always `button_to` for destructive actions; never `link_to ... data: { turbo_method: :delete }`.

This skill is a router. The depth lives in `references/`, organised by what you're doing. Pull in only the file(s) relevant to the task.

## Load when

| You're doing... | Read |
|---|---|
| Writing or modifying an ERB view, form, or `button_to` — confirms, redirects, `turbo_frame_request?`, `<dialog>` CSS, batch-form hidden-input gotchas | `references/views-and-forms.md` |
| Server-to-browser DOM mutation: `turbo_stream.*`, `broadcast_*_to`, model callbacks that broadcast, debugging "broadcast not arriving in browser" | `references/broadcasts-and-streams.md` |
| Client-side JS: Stimulus controller scope, popovers inside `<dialog>`, focus management around close, View Transition / FLIP morph animations | `references/stimulus-and-popovers.md` |
| Writing or debugging a system spec: `js_click_button`, `robust_fill_in`, `click_button_accepting_confirm`, sign-in flakes, sync points, broadcast assertions, `<dialog>` ESC | `references/system-specs.md` |
| Watching Action Cable in production: are broadcasts still being delivered, how late, how many clients connected | `references/cable-monitoring.md` |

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
| `click_button` / `click_link` returns but no POST / navigation | Selenium WebDriver click flake (Problem A) | `system-specs.md` |
| `fill_in` returns but field is empty; form posts blank | Autofocus + Selenium keystroke drop | `system-specs.md` |
| `accept_confirm` times out with "Unable to find modal dialog" | Turbo's synchronous `window.confirm` races Capybara's handler (Problem E) | `system-specs.md` |
| `find_by!` / `reload` / `count` fails right after a click in CI | DB queried before request finished | `system-specs.md` |
| `have_current_path` passes but assertion sees stale data | Redirect to same URL; page not re-rendered yet | `system-specs.md` |
| Sign-in form re-renders empty in test | Recaptcha leaked into test (truthy vs `== true`) | `system-specs.md` |
| Turbo confirm dialog text is literal `Delete "#{name}"?` | Single-quoted Ruby string in the ERB | `views-and-forms.md` |
| After Delete on show page, URL stays on show page | `turbo_stream.remove` finds no matching DOM element | `views-and-forms.md` |
| `<dialog>` visible in normal flow before `showModal()` | `display: flex` overrides implicit `display: none` | `views-and-forms.md` |
| `<dialog>` body scrolls the page, not itself | Flex chain broken at `<form>`; missing `min-height: 0` | `views-and-forms.md` |
| `NoMethodError: undefined method 'dom_id'` in a controller | Pass the model directly to `turbo_stream.*` | `broadcasts-and-streams.md` |
| `NoMethodError: undefined method 'dom_id'` in a model | `include ActionView::RecordIdentifier` | `broadcasts-and-streams.md` |
| Stimulus `data-action` button does nothing (controller loads fine) | `data-controller` on a sibling/descendant of the trigger | `stimulus-and-popovers.md` |
| Cross-section row move shows beige canon card under "Drafting" heading | `broadcast_replace_to` doesn't move elements; need `remove_to` + `prepend_to` | `broadcasts-and-streams.md` |
| Memoized aggregate goes stale on later broadcasts in production | Synchronous broadcast reuses the same Ruby instance | `broadcasts-and-streams.md` |
| `have_broadcasted_to([...]).from_channel(Turbo::StreamsChannel)` misses | `from_channel` applies a prefix Turbo doesn't use | `system-specs.md` |
| In production, WS subscribes but no Turbo Stream frames arrive | SolidCable listener thread died (`polling_interval: 0.5` as Float) | `broadcasts-and-streams.md` |
| Want to know delivery is still working *before* a user reports it | Nothing watches the cable after the handshake | `cable-monitoring.md` |
| Fixed popover hangs in space or closes on its own list scroll | Single "close on any scroll" instead of three-way split | `stimulus-and-popovers.md` |
| Enter on focused card highlights text instead of opening modal | Focus on `<div>`/`<article>`, not `<button>` | `views-and-forms.md` |

## Helper code

`spec/support/system_click_helpers.rb` and `spec/support/system_authentication_helpers.rb` are the source of truth for `js_click_button`, `robust_fill_in`, `click_button_accepting_confirm`, and `sign_in_as`. Don't re-invent. See `references/system-specs.md` for when each is required.
