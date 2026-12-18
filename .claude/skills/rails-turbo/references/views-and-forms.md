# Turbo views and forms

Everything you need when writing or modifying an ERB view or form that submits via Turbo. The patterns here are about the request lifecycle that `button_to` produces and the CSS quirks that come with native `<dialog>` and `button_to`'s implicit `<form>` wrapper.

## Building destructive actions: `button_to`

```erb
<%= button_to "Delete", path,
      method: :delete,
      data: { turbo_confirm: "Delete \"#{@thing.name}\"?" },
      class: "btn-danger" %>
```

Rules:
- Always `button_to` for destructive actions. Never `link_to ... data: { turbo_method: :delete }`. The `turbo_method` link form is the deprecated pattern, breaks without JS, removed from Rails 8 scaffolds, and was the cause of the broken Sign out we shipped here. `button_to` is what `rails generate scaffold` produces.
- Sign out is a `button_to "Sign out", session_path, method: :delete`. **Not** a GET endpoint that destroys the session — that's CSRF-able via `<img>`, prefetchers, and link-preview scanners. The destination after sign-out can be a GET (`logout_path` → "you've been signed out" page); the *action* must be DELETE.
- `data: { turbo_confirm: "..." }` lives on the `button_to`, not the form. The string is interpolated by Ruby — write it with **double quotes** so `#{}` works. Single-quoted strings produce a literal `"Delete \"#{name}\"?"` dialog (a real bug that shipped in this codebase).
- For redirects from `button_to` actions, prefer `redirect_to ..., status: :see_other` (303). Rails 8 defaults to 302 which mostly works with Turbo, but 303 is what Turbo documents and it removes a class of subtle navigation bugs.

## Turbo Stream in-place delete vs. redirect: `respond_to` + `data: { turbo: false }`

A common pattern: deleting from an **index page** should remove the item's UI element in place (no scroll reset, no navigation), while deleting from a **show page** should redirect to the index. Both use `button_to`. The controller can serve both:

```ruby
def destroy
  @comment.update!(state: :archived)
  respond_to do |format|
    format.turbo_stream { render turbo_stream: turbo_stream.remove(@comment) }
    format.html         { redirect_to post_comments_path(@post) }
  end
end
```

`button_to` always submits with `Accept: text/vnd.turbo-stream.html` — so by default *both* the index and show pages get the stream-remove response. The stream action removes the matching `<li id="comment_NNN">` element from the DOM. On the index that element exists and disappears cleanly. On the show page it doesn't exist, so nothing happens and the URL stays on the show path — the user is stranded.

**Fix for the show page:** add `data: { turbo: false }` to that button. This disables Turbo for that specific form submission, making it a plain HTML POST that reaches `format.html`:

```erb
<%# index card — stream response removes it in-place %>
<%= button_to "Delete", path, method: :delete, class: "btn-danger" %>

<%# show page — turbo:false bypasses the stream response, gets the HTML redirect %>
<%= button_to "Delete", path, method: :delete, data: { turbo: false }, class: "btn-danger" %>
```

Note that `turbo_confirm` is a Turbo-JS feature and won't fire when `turbo: false` is set. If the show page's button previously used `data: { turbo_confirm: "…" }`, remove it — an unambiguous "Delete" label on a full show page is sufficient. A spec that wraps the click in `accept_confirm { ... }` then fails with `Capybara::ModalNotFound`, because no confirm opens; change it to a plain `click_button`.

**Diagnosing the stuck-on-show-page symptom:** browser stays on the show URL after clicking Delete; the entity's `status` does change in the DB (check with `entity.reload`). That proves the request reached the server and the stream response fired — the controller side is fine. The stuck page is evidence that the stream action found no matching DOM element to remove and silently did nothing. Reach for `data: { turbo: false }` on the show page button.

## ERB `<%# %>` comments close at the first `%>` — usage examples inside them leak

`<%# comment %>` ends at the **first** `%>` encountered, even when the comment body contains a `%>` inside an example:

```erb
<%# Usage:
      <%= render "shared/widget",
            display_attr: :name %>   ← comment closes HERE, not at the line below
%>                                   ← rendered as literal `%>` text on the page
```

**Fix:** strip `%>` from any usage example inside a `<%# %>` block — truncate the example before its closing tag, or write it as a Ruby `#` comment instead.

```erb
<%# Usage:
      render "shared/widget", display_attr: :name
%>
```

## Modifier-`if` assignment raises `NameError` — but only when the condition is truthy

Generic Ruby, but it bites hardest in views:

```erb
<%= " #{m}" if (m = source_confidence_marker(...)) %>
```

This raises `NameError: undefined local variable or method 'm'` — **only when the condition is truthy**. In a modifier-`if` (`EXPR if COND`), Ruby parses `EXPR` before `COND`. A local exists only from the point of its assignment in *source order*; since `m` is *used* in `" #{m}"` — lexically before the `m = …` assignment in the modifier form — the parser compiles that `m` as a **method call**, not a local read. At runtime, if `COND` is truthy the body runs and the method call `m` raises; if `COND` is falsy the body never runs, so it silently "works." That's why it slips past spot-checks: it only blows up on the data that makes the branch fire.

**Fix:** assign in a statement position, then read:

```erb
<% if (m = source_confidence_marker(...)) %> <%= m %><% end %>
```

Now `m =` is parsed before `<%= m %>`, so `m` is a real local. Same rule outside ERB: `x = f; puts x if x`, not `puts x if x = f`.

## Shift-click to bypass `data-turbo-confirm` globally

A small global listener in `application.js` (capture phase) lets users hold Shift while clicking any confirm-protected delete button to skip the dialog entirely — useful for bulk cleanup:

```js
document.addEventListener("click", (event) => {
  if (!event.shiftKey) return
  const button = event.target.closest("[data-turbo-confirm]")
  if (!button) return
  // Strip the confirm attribute so this click goes through without a dialog.
  // Stash the original so non-shift clicks still confirm after the rAF restore.
  button.dataset._originalTurboConfirm = button.dataset.turboConfirm
  delete button.dataset.turboConfirm
  requestAnimationFrame(() => {
    button.dataset.turboConfirm = button.dataset._originalTurboConfirm
    delete button.dataset._originalTurboConfirm
  })
}, true)  // capture phase — fires before Turbo reads the attribute
```

The capture-phase listener ensures this fires before Turbo's own click handler reads `data-turbo-confirm`. The rAF restore ensures non-shift clicks on the same button still show the dialog. No-ops on non-confirm elements (`closest` returns null). Works on every `button_to` across all entities without touching individual views.

## `turbo_frame_request?` — context-aware form fields

The same form partial is often rendered both inside a Turbo Frame (modal-style) and as a standalone page. Cancel buttons, "back" affordances, and submit-redirect semantics that work in one context break in the other. The classic trap is `link_to "Cancel", :back` — fine on a standalone page, broken inside a Frame because the link's `href` is the HTTP `Referer` at render time and clicking it loads that URL *into the frame* (so the modal's frame shows e.g. the comments index list, instead of dismissing). Use the stock helper `turbo_frame_request?` to branch:

```erb
<% if turbo_frame_request? %>
  <button type="button" data-action="click->comment-modal#close">Cancel</button>
<% else %>
  <%= link_to "Cancel", post_comments_path(@post) %>
<% end %>
```

The conditional couples the partial to one specific Stimulus controller name. That's acceptable for a small project; once 3+ entities have their own modals it pays off to extract a helper or shared partial that takes the controller name as an arg.

## `<input type="hidden">` is NOT disabled by `fieldset[disabled]` — ghost params in batch forms

The HTML spec for `fieldset[disabled]` lists the form-control descendants it disables: text inputs, selects, textareas, buttons, etc. **Hidden inputs are not in that list.** A `<fieldset disabled>` wrapping `<input type="hidden" name="comments[][category_id]" value="42">` will still submit `42` for that slot.

One app had a dialog where only the fieldsets within the slider's current range are enabled; the rest are disabled. Before the picker added hidden inputs, this worked: text fields in disabled fieldsets weren't submitted, so each slot's data either fully appeared in params (enabled) or fully didn't (disabled). When the belongs_to picker landed, every fieldset gained a hidden pair of popup inputs — and those *did* submit even when disabled, creating ghost array entries: `params[:widgets]` ended up with 10 hash entries (all 10 slots) instead of however many slots the user enabled, with all but the enabled ones containing only the hidden fields.

**Fix at the controller:** filter the array to entries that include at least one always-submitted-by-enabled-fieldset key — typically the `:name` text input, which is empty-string-but-present for enabled slots and absent entirely for disabled slots.

```ruby
def widgets_params
  raw = params.expect(widgets: [[:name, :description, :category_id, :owner_id]])
  raw.select { |entry| entry.key?(:name) }  # disabled slots had only the hidden inputs
end
```

Alternative fix at the markup level: use the `disabled` attribute on the hidden inputs themselves (or omit them from disabled fieldsets via ERB conditional). Controller-side filter is more robust because it doesn't rely on every form author remembering the gotcha.

## Enter key selects/highlights a div instead of activating it — use `<button>`

The Enter key only fires a native `click` event on `<button>` and `<a>` elements. On any other focusable element (`<div tabindex="0">`, `<article>`, `<li>`, etc.), pressing Enter causes the browser's default block-element behavior — typically text-selection highlighting — rather than a click. This is a recurring source of keyboard-accessibility bugs that are invisible to mouse users.

**Symptoms:**
- Pressing Enter on a focused card/row visually highlights its text content but doesn't open the modal or trigger any action.
- Pressing Enter after closing a picker doesn't submit the form (focus landed on `<body>` or a non-button element).
- Tabbing to a clickable element and pressing Enter does nothing, or causes a momentary text-selection flash.

**Diagnosis checklist:**
1. Check `document.activeElement` in the console at the moment Enter is pressed. If it's a `<div>`, `<article>`, `<li>`, or `<body>`, the browser won't turn that Enter into a click.
2. Confirm the interactive intent is on a `<button>` (for actions) or `<a>` (for navigation) — not on the wrapper element.

**Fixes:**
- **For clickable cards / rows:** the interactive trigger should be a `<button type="button">` nested inside the card, not the card element itself (which is often a `<li>` or `<article>`). The `data-action="click->..."` can live on the `<article>` to handle mouse-click anywhere on the card, but the keyboard-activatable element should be the inner button. For example, in a row partial: `<article data-action="click->comment-modal#open">` with `<button type="button" class="comment-card__title">` inside.
- **For pickers:** after the picker closes, move focus to the form's submit button so Enter immediately submits the form. See the "Focus after picker close" pattern in `stimulus-and-popovers.md`.
- **Never use `tabindex="0"` on a div as a substitute for a button.** Even with a `keydown` Enter handler bolted on, you're reimplementing button semantics manually — missing Space activation, missing disabled state, missing form participation. Reach for `<button type="button">`.

## Top-level (non-frame) form POSTs must redirect on success — never `render`

A top-level form (one not wrapped in a `<turbo-frame>`) submits with `mustRedirect: true`. Turbo throws `Error: Form responses must redirect to another location` for **any** 2xx response that isn't a redirect. This is entirely client-side: the server request completes 200, so nothing reaches Sentry or the logs — the button animates, then the page never advances.

The trap is any "identical response regardless of branch" pattern — anti-enumeration flows (signup, password reset), idempotent-looking actions — that reaches for `render` on the success path because every branch is supposed to look the same:

```ruby
def create
  # ... anti-enumeration no-op or real work ...
  render :sent   # ✗ 200, no redirect → Turbo throws, page stuck
end
```

**Fix:** give the shared response its own `GET` route/action and redirect to it. This preserves the anti-enumeration property (every branch lands on the same URL) while satisfying Turbo:

```ruby
def create
  # ...
  redirect_to sent_path   # ✓ every branch redirects to the same place
end

def sent
end
```

This applies **only outside `turbo-frame` scope** — a form inside a `<turbo-frame>` is not constructed with `mustRedirect: true` and can render in place safely (that's the whole point of the frame section below). The `rails-authentication` skill's signup and password-reset `create` actions follow this redirect-to-`sent` pattern for exactly this reason.

## A form re-rendered after an error gets only what that action set

`create` runs `render :new` after a validation error, but the code in `new` doesn't
run. An instance variable set only in `new` is nil on the page that comes back.
Nothing raises if the template tolerates nil (`if @site_key.present?`,
`@site_key.to_s`), so the first try works and the retry is broken.

- **The same value on every request** (a public key, a flag): make it a
  `helper_method` and call that from the view, so no action can forget it.
- **Data loaded for the form** (options for a select): load it in a
  `before_action` that covers both actions. For `edit`, that means `update`.

In the request spec for the failed submit, check for something the form needs,
as well as the 422 and the error message.

## Turbo Frame + form: scoping 422s without breaking success redirects

**The problem:** a form that submits to a controller which either re-renders on 422 or redirects on success. Without a frame, a 422 does a full-body replacement. Turbo's `FormSubmission` state machine doesn't fully clean up across that body swap — the next submit on the re-rendered form fires into a dead-zone and is silently dropped. The user can type and click; nothing posts.

**The fix — two parts:**

**Part 1: wrap the form in a `<turbo-frame>`**

```erb
<%= turbo_frame_tag "my-form-frame" do %>
  <div class="form-wrap">
    <%= form_with model: [...], id: "my-form" do |f| %>
      <%= render "form", f: f %>
    <% end %>
  </div>
<% end %>
```

On a 422, Rails re-renders the same view. Turbo finds the matching `<turbo-frame id="my-form-frame">` in the response body and swaps only that — validation errors appear in place, `FormSubmission` finishes its lifecycle, the next submit works correctly.

Key constraint: **wrap only the form**, not surrounding UI that should persist across the 422 (e.g. a starter-card picker with radio checked states). HTML5's `form="my-form"` attribute works across frame boundaries — inputs outside the frame can still belong to the form.

**Part 2: add a `turbo:frame-missing` listener**

When the form succeeds and the controller redirects to a page with no matching frame element, Turbo renders a "Content missing" placeholder in the frame instead of navigating. Fix with a global listener in `application.js`:

```javascript
document.addEventListener("turbo:frame-missing", (event) => {
  event.preventDefault()
  event.detail.visit(event.detail.response.url)
})
```

This suppresses the placeholder and does a top-level `Turbo.visit` to the redirect URL — correct behavior for any success redirect that should navigate the whole page.

**The trap: `response.headers["Turbo-Frame"]` does NOT work**

You may encounter Stack Overflow answers or docs suggesting the server set a `Turbo-Frame` response header to control frame targeting on the response side. **This is wrong for Turbo 2.x.** Confirmed by reading `turbo.min.js` (v2.0.23) directly: both usages of that header name in the source *set* it on outgoing requests — neither reads it from incoming responses. Setting `response.headers["Turbo-Frame"] = "_top"` in a Rails controller has no effect on Turbo's behavior. This was confirmed the hard way: a full multi-round fix chain wired up the header, testing verified it was dead code, and `turbo:frame-missing` was the correct API all along.

**Full pattern summary**

| Scenario | Turbo behavior | Result |
|---|---|---|
| 422 re-render (same view, same frame) | Frame content replaced in place | ✓ Form errors show; next submit works |
| Success redirect to page with matching frame | Frame content replaced | ✓ Works if page has the frame |
| Success redirect to page with no matching frame (no listener) | "Content missing" placeholder in frame | ✗ User is stuck |
| Success redirect to page with no matching frame (+ listener) | `turbo:frame-missing` → `event.detail.visit(url)` → full-page nav | ✓ Correct |
| Response that isn't HTML (plain-text 403, JSON), any status | Ignored: no event, no placeholder, frame left as it was | Nothing to handle |

**A frame response that isn't HTML never reaches `turbo:frame-missing`.** `FrameController#loadResponse` proceeds only when `fetchResponse.responseHTML` is defined, and it is undefined unless the response's content type is HTML; `requestFailedWithResponse` goes through the same method (turbo-rails 2.0.23, `turbo.js`, checked 2026-11-22). So a plain-text 403 — rack-attack's default blocklist reply, for one — leaves the frame exactly as it was. Two consequences:

- A `turbo:frame-missing` handler only matters for an **HTML** response without the frame: an error page, a rate-limit page, a redirect to sign-in.
- **A spec for that handler must answer with HTML that lacks the frame**, or it tests Turbo, not the handler. One way, from a system spec: replace the browser's `fetch` with `execute_script` so only that frame's request gets a 429 with `Content-Type: text/html` and a body without the frame.

## CSS gotcha: `button_to` inside a flex action row

`button_to` wraps the `<button>` in a `<form class="button_to">`. In a flex container of action buttons (`<a>` "Edit", `<button>` "Delete", etc.), the form becomes the flex item, not the button — so the button doesn't sit at the same flex baseline as its peers. Fix is one global rule:

```scss
form.button_to { display: contents; }
```

`display: contents` makes the form invisible to layout — the inner `<button>` becomes a direct flex sibling of the surrounding `<a>`s.

## CSS gotcha: `display: flex` on `<dialog>` makes it visible when closed

Browsers give `<dialog>` an implicit `display: none` when the element doesn't have the `open` attribute. An explicit `display: flex` in your CSS **overrides that default**, making the dialog render in normal document flow even when closed.

```scss
/* Wrong — dialog is always visible, display:flex beats the browser's implicit display:none */
dialog.my-dialog {
  display: flex;
  flex-direction: column;
}

/* Right — only apply flex layout when the dialog is actually open */
dialog.my-dialog {
  &[open] {
    display: flex;
    flex-direction: column;
  }
}
```

This is subtle because `display: flex` doesn't appear to be doing anything wrong — it's the right layout for the dialog's interior. The fix is purely about scoping it to `[open]`. Symptoms: the dialog renders at the bottom-left of the page in its natural document position (since `<dialog>` without `open` isn't `position: fixed`/`absolute` by default), partly off-screen or overlapping other content.

## CSS gotcha: flex children inside a `<form>` don't inherit dialog's flex context

A `<dialog>` styled as a flex column with a `<form>` inside it: the form is the flex child, but the form itself is a plain block element. CSS rules like `flex: 1` and `overflow-y: auto` on elements *inside* the form only work if their **direct parent is also a flex container**.

```
dialog (display:flex, flex-direction:column)
  └── .header (flex-shrink:0) ← direct flex child, works fine
  └── form (plain block — NOT a flex container unless you make it one)
       └── .slider-row (flex-shrink:0) ← parent is form (block), flex rules do nothing
       └── .body (flex:1; overflow-y:auto) ← same — the flex:1 is a no-op
```

Result: `.body` never gets a constrained height, `overflow-y: auto` never shows a scrollbar, and scrolling the dialog scrolls the page behind it instead.

**Fix:** make the form itself a flex column that fills its parent:

```scss
dialog.my-dialog form {
  flex: 1;           /* fill remaining height in the dialog's flex layout  */
  display: flex;
  flex-direction: column;
  min-height: 0;     /* critical — see below */
}
```

The `min-height: 0` is the second half of the fix. By default, a flex child's `min-height` is `auto`, meaning it won't shrink below its natural content height. Without `min-height: 0`, the form (and through it the body) expands to show all content and never overflows — so `overflow-y: auto` still never fires. Add `min-height: 0` to both the form and the scrollable body element:

```scss
.my-dialog__body {
  flex: 1;
  min-height: 0;    /* allows the element to shrink; overflow-y:auto then kicks in */
  overflow-y: auto;
}
```

**Diagnosing:** the dialog scrolls the page, not its own contents. Inspect the `.body` element — if its computed height equals its scrollHeight (i.e. no overflow), the problem is `min-height: auto` preventing shrink. If `.body`'s computed height is huge (larger than the dialog), the problem is the `<form>` isn't a flex container so `flex:1` did nothing and `body` got its natural, unconstrained height.

## `<form method="dialog">`: every button without `type` closes the dialog

A `<button>` with no `type` attribute is a submit button, and submitting a
`method="dialog"` form closes the dialog. That is what the Close button relies
on. Any other button in the same action bar (Back, Refresh, Copy) closes the
dialog too, in addition to running its own action, unless it says
`type="button"`:

```erb
<form method="dialog" class="modal__actions">
  <button type="button" data-action="modal#back">Back</button>
  <button>Close</button>
</form>
```

## CSS gotcha: a class that sets `display` overrides the `hidden` attribute

The browser hides `[hidden]` elements with a rule of its own,
`display: none`. Any stylesheet rule that sets `display` on the same element
beats it. So a button styled `.btn { display: inline-flex }` stays visible
after `element.hidden = true`, and nothing reports an error. This is the
general form of the `display: flex` on `<dialog>` gotcha above.

Fix it once for the whole app, in `application.scss`:

```scss
[hidden] { display: none !important; }
```

or only where it bites: `.btn[hidden] { display: none; }`.

## `datetime-local` is read in the server's zone; send the browser's zone

`<input type="datetime-local">` (`form.datetime_local_field`) sends a bare wall-clock time with no offset: `2026-10-20T19:00`. Rails parses it in `Time.zone`, which is UTC unless the app sets otherwise. Someone in US Eastern who types 19:00 gets 19:00 UTC, four hours earlier than they meant — a scheduled start can land in the past and fire at once.

Send the browser's IANA zone name with the form, and parse in that zone. A Stimulus controller on the form fills a hidden field, and can name the zone in the label so the person sees which zone they're typing in:

```js
// browser_time_zone_controller.js
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["field", "zone"]

  connect() {
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    if (!zone) return
    this.fieldTarget.value = zone
    this.zoneTargets.forEach((el) => { el.textContent = zone })
  }
}
```

```erb
<%= form_with model: @event, data: { controller: "browser-time-zone" } do |form| %>
  <%= form.label :starts_at do %>Starts at (<span data-browser-time-zone-target="zone">your browser's time zone</span>)<% end %>
  <%= form.datetime_local_field :starts_at %>
  <%= form.hidden_field :time_zone, data: { browser_time_zone_target: "field" } %>
<% end %>
```

In the controller:

```ruby
zone = Time.find_zone(params.dig(:event, :time_zone))   # nil for a blank, missing or unknown name
return head :bad_request unless zone                    # or re-render with an error
starts_at = zone.parse(value) if value.present?         # nil, not an exception, for an unparseable value
```

`Time.find_zone` takes IANA names ("America/New_York") and applies the offset in force on the chosen date, so daylight saving is handled: 19:00 on 2026-10-20 is 23:00 UTC, 19:00 on 2026-12-20 is 00:00 UTC the next day (checked on Rails 8.1.3, 2026-10-27). Refuse a missing or unknown zone rather than falling back to UTC, which is the same bug again without any sign of it.

To show stored times in the viewer's zone without per-user settings, render `<time datetime="<%= t.iso8601 %>">` and format it with `toLocaleString` in a small Stimulus controller.

Two related details:

- If a past time is invalid (a start time), compare against `Time.current` with a short grace period, a minute or so, so a form submitted slowly isn't refused.
- Filling an empty field with "now" at page load makes an untouched field look chosen. When a blank value means something ("start at once"), fill it on focus instead, and clear it again on blur if the person left it unchanged.

## `form_with url:` needs `scope:` when the controller uses `params.expect`

`form_with url: some_path` with no `model:` names its fields at the top level — `email`, not `invite[email]`. A controller written the Rails 8 way, `params.expect(invite: [:email])`, then raises `ActionController::ParameterMissing`, which Rails answers with **400 Bad Request**. In the browser that can look like a form that did nothing, or like a success if a flash or a Turbo response covers it.

Give the form the scope the controller reads:

```erb
<%= form_with url: widget_invites_path(widget), method: :post, scope: :invite do |f| %>
  <%= f.email_field :email %>   <%# name="invite[email]" %>
<% end %>
```

`form_with model: @invite` takes its scope from the model; `url:` alone gets none (checked on Rails 8.1.3, 2026-10-27).

A request spec that builds its params by hand (`post path, params: { invite: { email: "x" } }`) sends what the controller expects, not what the page sends, so it passes either way. The `rails-testing` skill's `references/rspec-patterns.md` § "Post what the rendered form sends" has a spec that catches it.
