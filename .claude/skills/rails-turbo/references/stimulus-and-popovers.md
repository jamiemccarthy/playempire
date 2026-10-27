# Stimulus and popovers

Client-side JS patterns: Stimulus controller scope, the `position: fixed` popover-inside-`<dialog>` pattern, focus management around `<dialog>` close, and the View Transition / FLIP animations that make the modal-to-row morph feel native.

## Stimulus controller scope

The most common "button does nothing" mystery that isn't the Selenium click flake: `data-controller` is on the wrong element.

Stimulus resolves a controller for `data-action` by walking **up** the DOM from the element that carries the action, looking for an ancestor with the matching `data-controller`. It cannot see siblings, cousins, or descendants of the trigger — only its own ancestor chain.

**Classic failure pattern:**

```html
<!-- Wrong — the button is outside the dialog, so it can't reach the controller on the dialog -->
<button data-action="click->my-controller#open">Open</button>

<dialog data-controller="my-controller" data-my-controller-target="dialog">
  ...
</dialog>
```

`data-controller` is on the `<dialog>`; the trigger is a sibling. The action is silently ignored — no error, no event, nothing happens. Confirmed by checking `Stimulus.router.modules.map(m => m.identifier)` in the browser console — if the controller appears there, it's loading fine; the problem is purely scope.

**Fix:** move `data-controller` to a **common ancestor** of both the trigger and the dialog:

```html
<!-- Right — .app-content wraps both the trigger button and the dialog -->
<div class="app-content" data-controller="my-controller">
  <button data-action="click->my-controller#open">Open</button>
  <!-- ... page content ... -->
  <dialog data-my-controller-target="dialog">...</dialog>
</div>
```

Targets (`data-*-target`) only need to be descendants of the controller element, not direct children — they can sit arbitrarily deep in the subtree. Only `data-controller` placement determines the scope boundary.

## Key filters match modifiers exactly

An action like `keydown.tab->search#complete` fires only when the event's Meta,
Ctrl, Alt and Shift state is exactly what the filter names. Stimulus compares
all four (stimulus-rails 1.3.4, `keyFilterDissatisfied` in the bundled
`stimulus.js`, checked 2026-10-27):

```js
keyFilterDissatisfied(event, filters) {
  const [meta, ctrl, alt, shift] = allModifiers.map((modifier) => filters.includes(modifier))
  return event.metaKey !== meta || event.ctrlKey !== ctrl || event.altKey !== alt || event.shiftKey !== shift
}
```

So `keydown.tab` does **not** fire for Shift+Tab, and `keydown.enter` does not
fire for Ctrl+Enter. To catch both, list both:
`keydown.tab->search#complete keydown.shift+tab->search#complete`.

This is often what you want: a field can take over Tab (for completion,
calling `preventDefault`) while Shift+Tab keeps the browser's meaning and moves
focus out, with no extra code. It bites when you assume a filter catches the
key with or without Shift and a modified press slips through.

## Nested `<dialog>` is HTML-invalid — use a `position: fixed` div popover instead

A `<dialog>` element cannot legally contain another `<dialog>`. Browsers handle the invalidity in inconsistent ways (display:none on the inner, focus-trap leaking, escape closes the outer). So when you need a picker/popover that triggers from *inside* an existing modal `<dialog>` (e.g. a belongs_to picker inside a modal), don't reach for another `<dialog>`. Use a plain `<div>` with `position: fixed`, give it a `[data-open]` attribute toggled by Stimulus, and `z-index: 9000`-ish so it stacks above the open dialog. Position it by computing the trigger's `getBoundingClientRect()` on open.

### Three-way scroll behavior

A fixed popover doesn't scroll with its trigger, so you need a `window` scroll listener (`{capture: true, passive: true}`). But "close on any scroll" is too aggressive. The right three-way split:

- Scroll *inside* the popover itself (e.g. the candidate list) → early-return: `if (popoverTarget.contains(event.target)) return`. Let the list scroll freely.
- Scroll outside the popover, no scrollable ancestor → `_reposition()` only. Popover stays open.
- Scroll outside the popover, there IS a scrollable ancestor (e.g. a modal turbo-frame with `overflow-y: auto`) AND the trigger has scrolled out of that ancestor's visible area → `close()`.

Implementation: on `open()`, call `_findScrollableAncestor(trigger)` once — walk up the DOM via `getComputedStyle` checking for `overflow: auto|scroll`. In the scroll handler (throttled with `requestAnimationFrame`), compare `trigger.getBoundingClientRect()` against `ancestor.getBoundingClientRect()` to decide reposition vs close.

### Flip above when near the viewport bottom

The default "place popover below the trigger" clips when the trigger is near the bottom of the viewport. Check available space and flip: compute `spaceBelow = window.innerHeight - rect.bottom` and `spaceAbove = rect.top`. If `popHeight + margin > spaceBelow && spaceAbove > spaceBelow && rect.top - popHeight - margin >= 0`, place the popover above. If both directions would clip, prefer below and accept it. Set `pop.dataset.side = "above"|"below"` so CSS can flip any arrow indicator. This runs both at open and on every scroll reposition, so the popover naturally flips as the trigger scrolls near the viewport edge.

**Critical ordering:** measure `pop.offsetHeight` (needed for the flip calculation) **after** setting `pop.dataset.open = ""`. If the popover is CSS-hidden before `[data-open]` is set, `offsetHeight` returns 0 and the flip condition never triggers. Setting `data-open` first then calling `_reposition()` is safe — both happen synchronously in the same JS task, so the browser batches them into a single paint with no visible flash.

**Viewport-height caveat:** the "prefers below when both directions would clip" branch is not testable in Capybara — viewport height isn't reliably resizable per-example across headless Chrome versions. See `system-specs.md` § "Viewport height is not controllable per-example in Capybara" for why this code path is verified by eye / unit tests rather than system specs.

### Focus after picker close — focus the submit button, not a blur

When the picker closes, the browser restores focus to the trigger element synchronously after the popover hides. A direct blur in the close handler fires before that restoration. The correct pattern: in `requestAnimationFrame`, find the surrounding form's submit button and call `.focus({ preventScroll: true })`. This lets the user press Enter to submit the form immediately after selecting a value. `preventScroll: true` prevents the modal from auto-scrolling to reveal the submit button.

```js
close() {
  delete this.popoverTarget.dataset.open
  this._removeListeners()
  // Browsers restore focus to the trigger synchronously after the popover
  // hides; defer past that restoration with rAF.
  requestAnimationFrame(() => {
    const form = this.element.closest("form")
    if (!form) return
    const submit = form.querySelector('button[type="submit"], input[type="submit"]')
    if (submit) submit.focus({ preventScroll: true })
  })
}
```

### Scroll listener registration race

When opening, `.focus()` on the search input can trigger the browser's auto-scroll-into-view, which fires any `scroll` listener bound in the same call stack. Wrap the `addEventListener` in its own `requestAnimationFrame` so the auto-scroll completes before the listener is active:

```js
requestAnimationFrame(() => {
  window.addEventListener("scroll", this._onScroll, { capture: true, passive: true })
})
```

## Focus management around `<dialog>` close — defer with rAF

After `<dialog>.close()`, focus restores synchronously *after* the popover hides. A `.blur()` or `.focus()` call in your close handler fires too early — before the browser's restoration. Wrap it in `requestAnimationFrame` to defer past the restore:

```js
requestAnimationFrame(() => trigger.blur())
```

Use `.focus({ preventScroll: true })` whenever you don't want the browser to auto-scroll-into-view as a side effect of focusing — the auto-scroll otherwise jumps the page (and, inside a scrollable modal, can scroll the modal body in unexpected ways).

This is the same family of defer-past-browser-internal-async pattern as the 80ms broadcast heuristic documented in `broadcasts-and-streams.md`. Stacking three or more of these is a smell.

## View Transition + FLIP animations for `<dialog>` open/close

When morphing a modal `<dialog>` open/closed to its triggering row (e.g. clicking a widget card opens the modal "growing out" of the row, submitting it morphs back), use the View Transitions API if available, with a FLIP-style fallback. The basic shape:

1. Before opening: record the trigger's `getBoundingClientRect()`.
2. Open the dialog (`showModal()`).
3. Apply a `transform` from "row rect → dialog rect" and animate to identity. For closing, animate in the reverse direction toward the row's *current* rect (which may have moved since open — see below).

The 80ms broadcast-arrival heuristic (see `broadcasts-and-streams.md`) is load-bearing here: on modal save that mutates the row, you must wait for the broadcast to apply before measuring the row's new location, or the morph targets the old position. Listen for `turbo:submit-end`, then `setTimeout(..., 80)`, then measure and animate.

### View Transition: only ONE element can hold a `view-transition-name` per snapshot

The browser takes two snapshots: OLD (before the callback) and NEW (after). If both the source and destination element have the same `view-transition-name` in a single snapshot, the transition breaks — the browser can't decide which to morph from/to.

**Name-swap-inside-callback pattern:**

1. Set the name on the **source** element *before* calling `startViewTransition`.
2. Inside the callback, *remove* it from the source and *add* it to the destination, then do the DOM mutation (e.g. `showModal()`).
3. OLD snapshot: source has the name, destination does not. NEW snapshot: destination has the name, source does not.

```js
card.style.setProperty("view-transition-name", "card-modal")

const t = document.startViewTransition(() => {
  card.style.removeProperty("view-transition-name")
  dialog.style.setProperty("view-transition-name", "card-modal")
  dialog.showModal()
})

t.finished.finally(() => dialog.style.removeProperty("view-transition-name"))
```

**Use `.finally()`, not `.then()`, for cleanup.** `.then()` only runs on success — if the transition is interrupted (user navigates, another transition starts), the name stays on the element and poisons future transitions. `.finally()` runs in both cases.

### FLIP fallback: force a reflow between "start" transform and "play" transition

For a manual FLIP open animation: set the starting transform with `transition: "none"`, then immediately restore the transition and clear the transform. Without a forced reflow between the two, the browser batches both style writes and never renders the starting state — the element just appears at its destination without animation.

```js
dialog.style.transition = "none"
dialog.style.transform  = `translate(${tx}px, ${ty}px) scale(${sx}, ${sy})`

dialog.getBoundingClientRect()   // force reflow — browser must render starting state

dialog.style.transition = `transform 200ms ease-in-out, opacity 200ms ease-in-out`
dialog.style.transform  = ""     // play to natural position
```

### Filter `transitionend` by `propertyName` to avoid double-cleanup

When multiple CSS properties transition simultaneously (e.g. `transform` and `opacity`), `transitionend` fires once per property. Without filtering, cleanup runs twice:

```js
const onEnd = (e) => {
  if (e.propertyName !== "transform") return   // ignore opacity, etc.
  dialog.removeEventListener("transitionend", onEnd)
  dialog.close()
  cleanupAfterClose()
}
dialog.addEventListener("transitionend", onEnd)
```

## `<dialog>` ESC: intercept `cancel` to animate before closing

The browser fires `cancel` on a `<dialog>` when the user presses ESC, then immediately hides it. `preventDefault()` stops the instant-hide so you can run an animation first:

```js
dialog.addEventListener("cancel", (e) => {
  e.preventDefault()
  this.close()   // your animated close path
})
```

Without this, ESC bypasses the Stimulus close action entirely and the dialog vanishes without animation (or cleanup, including any `view-transition-name` removal you'd queued).

## `_isClosing` guard against double-close races

If close can be triggered from multiple sources (ESC fires `cancel`; user clicks ✕; `closeIfSuccess` fires twice), the second call can start a new animation while the first is mid-flight. A boolean guard prevents this:

```js
close() {
  if (this._isClosing) return
  this._isClosing = true
  // ... animate ...
}

_cleanupAfterClose() {
  this._isClosing = false   // reset so the dialog can be re-opened
}
```

## Modal open-guard: narrow to the form, not the whole actions container

When an entity card has both an Edit link (opens the modal) and a Delete `button_to` (must NOT open the modal), the modal `open` action's "don't open if the click was on Delete" guard should target the form, not the whole actions row:

```js
open(event) {
  if (event.target.closest("form.button_to")) return   // Delete form only
  if (this._isClosing) return
  // ... open modal ...
}
```

`button_to` wraps its `<button>` in a `<form class="button_to">`, so `form.button_to` is precise. Guarding against the whole actions container (e.g. `.card__actions`) also suppresses clicks in the padding *between* the Edit link and the Delete button — a dead zone that looks like a CSS bug but is actually a JS one.

## `turbo:submit-end` listener for modal-close-on-success

The cleanest signal that a form inside a Turbo Frame has successfully submitted is the `turbo:submit-end` event on the form, with `event.detail.success === true`. This fires after the response has been processed (the frame's content has been updated or, in one app's pattern where the controller clears the frame, after the frame is emptied). Bind it once per dialog open and tear down on close to avoid handler leaks across re-opens:

```js
open() {
  this.dialogTarget.showModal()
  this._onSubmitEnd = this._handleSubmitEnd.bind(this)
  this.element.addEventListener("turbo:submit-end", this._onSubmitEnd)
}

close() {
  this.element.removeEventListener("turbo:submit-end", this._onSubmitEnd)
  this.dialogTarget.close()
}

_handleSubmitEnd(event) {
  if (!event.detail.success) return
  // 80ms close-delay so broadcasts have time to move the row across
  // sections before we measure it for the close morph.
  setTimeout(() => this.close(), 80)
}
```

## Listening for Turbo frame events

Checked against turbo-rails 2.0.23 (Turbo 8) on 2026-09-27, by reading its
bundled `turbo.js`.

### `turbo:before-fetch-request` also fires on hover

Turbo 8 fetches a link ahead of time when the pointer rests on it. That fetch
dispatches `turbo:before-fetch-request` with the **link** as its target, and
the event bubbles through every ancestor, frames included. A listener that
treats the event as "the user is navigating" (recording history, saving
scroll position, showing a spinner) therefore also fires when someone merely
hovers over a link.

A real frame navigation's fetch targets the `<turbo-frame>` itself, and a form
submission's targets the `<form>`. Filter on that:

```js
beforeFetch(event) {
  const source = event.target
  const real = source === this.frameTarget ||
               (source.tagName === "FORM" && this.frameTarget.contains(source))
  if (!real) return
  // ...a navigation of this frame really is starting
}
```

### `turbo:frame-load` fires after the new content is already visible

Turbo swaps the new content into the frame, then waits for two repaints before
dispatching `turbo:frame-render` and `turbo:frame-load`. In that gap, a user
or a system spec can see the new content and act on it. A `frame-load` handler
that then resets state, such as scrolling the frame's container back to the
top, undoes what they just did. In specs this shows up as an intermittent
failure.

To act at the moment the content is swapped in, wrap Turbo's render function
in `turbo:before-frame-render`:

```js
// data-action="turbo:before-frame-render->modal#pageRendering"
pageRendering(event) {
  const render = event.detail.render
  event.detail.render = async (currentElement, newElement) => {
    await render(currentElement, newElement)
    this.scrollerTarget.scrollTop = 0
  }
}
```

To know that a navigation has started, as soon as the link is clicked, listen
for `turbo:before-fetch-request` (filtered as above) rather than waiting for
`frame-load`.

## State the user chose, inside a frame that reloads

A Stimulus controller that lives *inside* a Turbo frame, and keeps a choice
such as a sort column or filter text as instance state, loses it every time the
frame reloads: the frame's content is replaced, the controller disconnects, and
a new one connects in its default state. On a page whose frames refresh after
each user action, the choice undoes itself within seconds. A spec that sorts
once and checks the order passes anyway, because nothing in it reloads the
frame.

Keep the choice somewhere that survives the reload:

- **A controller outside the frame.** Put the controller (and its controls, if
  they can live outside) on an element that isn't replaced, and have it
  re-apply the state when the frame loads.
- **`sessionStorage`, re-applied in `connect()`.** Wrap every read and write
  in `try`/`catch`: storage can throw in private windows and some embedded
  previews, and the page should still work, just without remembering.

```js
const STORAGE_KEY = "sector-table"

connect() {
  const saved = this.load()
  if (saved.key) this.applySort(saved.key, saved.descending)
}

load() {
  try {
    return JSON.parse(sessionStorage.getItem(STORAGE_KEY)) || {}
  } catch (_error) {
    return {}
  }
}

save(state) {
  try {
    sessionStorage.setItem(STORAGE_KEY, JSON.stringify(state))
  } catch (_error) {
    // Storage unavailable: the choice just won't survive a reload.
  }
}
```

Spec it by setting the state, reloading the frame the way the app does, and
asserting the state is still applied. Break the re-apply step once to confirm
that spec can go red.

## Browsing a set of pages inside a modal's turbo-frame

For example, a help manual that opens in a modal, where the reader follows
links from page to page without leaving the page underneath. Checked in
headless Chrome against Turbo 8.0.23 (turbo-rails 2.0.23) on 2026-09-27.

### One set of views, standalone and inside the modal

Each browsable page wraps its content in the same frame, with `target: "_top"`:

```erb
<%= turbo_frame_tag "manual-modal", target: "_top" do %>
  ...page content and links...
<% end %>
```

The host page holds an empty frame with the same id and no `target`:

```erb
<dialog data-modal-target="dialog">
  <div class="modal__scroll">
    <turbo-frame id="manual-modal" data-modal-target="frame"></turbo-frame>
  </div>
  <form method="dialog" class="modal__actions">
    <button type="button" data-modal-target="back" data-action="modal#back" hidden>Back</button>
    <button>Close</button>
  </form>
</dialog>
```

- **Opened on their own**, the pages' `_top` target makes every link an
  ordinary page visit, so the address bar and browser history follow along.
- **Inside the host's frame**, links stay in the frame and the host page's URL
  never changes. What decides is the frame that made the request: Turbo copies
  the response frame's *contents* into it, not its attributes, so the
  response's `target="_top"` never reaches the host's frame.
- **Every link inside the frame must lead to a page that renders the same
  frame id.** Otherwise the frame shows "Content missing" and fires
  `turbo:frame-missing`. Check this especially when the pages come from
  generated HTML.

To open the modal at a particular page, set `frame.src` and call
`showModal()`. Two things about `src`:

- **Setting it always fetches**, even when it is the URL the frame already
  shows. It fires `turbo:before-fetch-request` with the frame as target, like
  any other load.
- **A `loading="lazy"` frame in a closed dialog fetches nothing until the
  dialog is shown.** Setting `src` and then calling `showModal()` is fine; the
  load starts when the frame appears.

Links elsewhere on the host page (a help pane, say) can open the modal instead
of navigating away. A delegated click handler on their container calls
`event.preventDefault()` and `this.dispatch("manual", { detail: { url } })`;
with both controllers on the same element, wire it as
`data-action="help:manual->modal#openAt"`. Leave modified clicks alone
(`event.metaKey || event.ctrlKey || event.shiftKey || event.altKey ||
event.button !== 0`), so Cmd-click still opens a new tab.

### A Back button for the modal's frame

The browser's Back button leaves the host page, so a modal you can browse
needs its own. It keeps a list of `{ url, scroll }` entries, oldest first:

- **Reset the list** whenever the modal is opened at a page.
- **On `turbo:before-fetch-request` from the frame** (filtered as in "`turbo:before-fetch-request` also fires on hover" above), unless going back: save the scroll
  container's `scrollTop` into the last entry, then append
  `event.detail.url.href` unless it equals the last entry's URL. That
  comparison also covers opening the modal on the page it already shows,
  whose refetch arrives here too.
- **Back:** remove the last entry, set a `goingBack` flag, and set `frame.src`
  to the new last entry's URL.
- **On `turbo:before-frame-render`** (wrapping the render as in
  "`turbo:frame-load` fires after the new content is already visible"
  above): scroll to the saved position if going back, otherwise to 0, then
  clear the flag.
- **Hide Back** while the list has fewer than two entries. It lives in the
  dialog's `method="dialog"` form, so it needs `type="button"`, and if a class
  sets its `display`, it needs a `[hidden]` rule (both in
  `views-and-forms.md`).

Adding the entry when the navigation *starts*, not when the page arrives,
keeps Back correct for a click made immediately after following a link.
