# Playempire styleguide

Load this before writing SCSS or building new UI.

The system is small on purpose. Its value is that a screen built next year
looks like it belongs beside a screen built today, and that only holds if new
work reaches for the names below instead of inventing values. A literal hex
code, font stack, or pixel measurement in a component is a bug — add a token
first.

- Tokens: `app/assets/stylesheets/_tokens.scss`
- Base styles and components: `app/assets/stylesheets/_app.scss`
- Both are pulled in by `application.scss`, which dartsass compiles to
  `app/assets/builds/application.css`

On pages and in mail, the site's name is two words, **Play Empire**.
"Playempire" is the name of the repository and the Rails module only.

---

## The idea

The game is called *Empire* and it is 50 years old. Those are two different
worlds — 19th-century imperial cartography and a 1977 time-shared mainframe —
and the design uses both rather than choosing.

**The surface is a nautical chart read at night.** Not a computer terminal.
That distinction does most of the work: charts are printed, drawn with
instruments, and flat. So this system has no glow, no scanlines, no flicker,
no CRT curvature, and no drop shadows. Depth comes from luminance alone.

Empire is substantially a naval game — transports, destroyers, submarines,
carriers — and the map is mostly sea, which is why the chart reading is honest
rather than borrowed.

### Why magenta

The accent is chart magenta, `#ff3d8b`. On real nautical charts, magenta marks
every navigational aid, light, and caution. It was chosen by cartographers
because it stays legible under the red lighting used to preserve night vision.

It is also, practically, a way out of a trap: a "dark terminal" brief lands on
black-and-phosphor-green by reflex, and that palette says nothing about this
particular game. Magenta comes from the subject rather than from the genre.

### Why these two typefaces

| Role | Face | Why |
|---|---|---|
| Display | **Spectral**, weight 600 | A serif drawn for screens, with crisp wedge serifs. The *Empire* half. Chosen over a high-contrast face such as Bodoni, whose hairline-thin strokes break up at small sizes on a dark ground. |
| Everything else | **Inconsolata**, bold at 800 (`--pe-weight-mono-bold`) | A monospace drawn for code listings. A game whose original interface was a character grid should be set in a face that assumes one. Its characters are half an em wide, narrower than most monospaces, so more of a wide Empire table fits on a line. |

The pairing is the whole idea, so **neither may drift into the other's
territory**: no serif in the interface, no monospace in a page title. Headings
`h1`–`h3` are display; `h4` and below drop to mono, because past that point a
heading is labelling a control rather than titling a piece of writing.

Loaded from Google Fonts in `app/views/layouts/application.html.erb`. Both
have full local fallback stacks, so a blocked or slow font request degrades to
a serif and a monospace rather than to the browser default sans.

---

## Color

### Semantic tokens

Never use a `--pe-palette-*` value in a component. Those are raw pigments; the
semantic names below are the interface.

**Surfaces** — three levels, distinguished by luminance only.

| Token | Use |
|---|---|
| `--pe-surface-base` | The page. Open sea. |
| `--pe-surface-raised` | A panel sitting on the page. |
| `--pe-surface-overlay` | A panel sitting on a panel — a dialog, a popover. |
| `--pe-surface-accent` | A magenta-filled block. Rare, and never large. |

On the play page the sidebar and the transcript are raised panels, and the map
sits on the base with the chart behind it. They are told apart by luminance
alone, with no line between them, so a box inside the sidebar uses overlay.

**Text**

| Token | Use |
|---|---|
| `--pe-text-primary` | Body copy and headings. |
| `--pe-text-secondary` | Labels, hints, captions, metadata. |
| `--pe-text-disabled` | Unavailable controls only. Never for de-emphasis — use secondary. |
| `--pe-text-on-accent` | Text on `--pe-surface-accent`. |
| `--pe-text-accent` | An inline link, or a single emphasized value. |

Primary text is `#d8cfb8` — chart paper, not white. Pure white on near-black
is the fastest way to make a dark interface look like every other dark
interface, and it glares when someone is reading a map for an hour.

**Allegiance** — who something belongs to.

| Token | Meaning |
|---|---|
| `--pe-allegiance-own` | Your forces and cities. |
| `--pe-allegiance-foe` | Hostile. |
| `--pe-allegiance-neutral` | Unclaimed land and neutral holdings. |

These are deliberately separate from the accent. **The accent means "you can
act on this"; allegiance means "this belongs to someone."** Overloading one
color with both is how a strategy map stops being readable, and it will be
tempting the first time a unit panel needs a button.

**Status** — `--pe-status-ok`, `--pe-status-warning`, `--pe-status-danger`.
Note that `ok` and `own` share a pigment, and `danger` and `foe` share one.
That is intended: the enemy is the danger.

**Units on the map** — what a unit marker's units are for.

| Token | Meaning |
|---|---|
| `--pe-unit-military` | At least one unit there is a military type. |
| `--pe-unit-economic` | Every unit there is an economic type. |
| `--pe-unit-edge` | The thin dark outline around every marker, and the inside of a hollow one. |

`--pe-unit-military` shares its pigment with `--pe-allegiance-foe` and
`--pe-status-danger`. Every marker the map draws is the player's own, so here
red means military, not hostile. If other countries' units are ever drawn,
revisit this: a red marker would then read as an enemy. Blue is its own
pigment, kept clear of the cyan that means the player's own forces. The dark
edge is what keeps a red marker visible on a map layer's magenta fill.

The marker's size (`--pe-unit-width`, `--pe-unit-height`) follows the map's
zoom but has a floor in pixels, so hollow and solid stay distinguishable at
the smallest zoom step.

**Distribution routes** — `--pe-route-distribution`, the line and arrowhead
the map's Distribution layer draws from each distributing sector to its
center. It shares the amber pigment with `--pe-status-warning`; on the map it
means a route, not a warning. It is kept apart from the magenta of a route
typed on the command line, which is the accent's "you can act on this", and a
sector with no route gets the same red cross a refused step does.

### Contrast

Every text token clears WCAG AA (4.5:1) on the surface it is documented
against. Primary on base is about 12:1; the accent on base is about 5.6:1,
which is why the accent is fine for a link but must not be dropped to a small
caption size.

**Color is never the only signal.** Inline links are underlined as well as
colored; allegiance is paired with a shape or label on the map, never left to
hue alone. Roughly one man in twelve cannot separate the red and cyan this
system uses for foe and own.

One place falls short of this. On a unit marker, hollow and solid (some unit
below 100% efficiency, or none) is a difference of shape, but military and
economic differ only by color. The words are in the marker's hover text and
`aria-label`.

---

## Buttons and the surface contract

Each variant in `_app.scss` carries a `SURFACES:` comment naming where it is
legible. **That comment is a contract.** Using a variant off-contract is the
likeliest way to break this system, because it fails quietly and only in one
panel — a magenta button on a magenta surface is invisible, and nothing
errors.

| Variant | Use | Surfaces |
|---|---|---|
| `.pe-btn-primary` | The one action the screen is asking for. At most one visible at a time. | base, raised, overlay |
| `.pe-btn-secondary` | Anything else safe to press. | base, raised, overlay |
| `.pe-btn-quiet` | Tertiary — "cancel", "not now". Must not compete. | all, including accent |
| `.pe-btn-danger` | Irreversible: disbanding a unit, abandoning a city, leaving a game. Never the default focus of a form. | base, raised, overlay |

---

## Links

Three contexts, because a link inside a paragraph has to be findable while
reading and a navigation target does not.

- **In prose** (bare `a`) — magenta and underlined.
- **Navigation** (`.pe-link-nav`) — uppercase mono, secondary color, underline
  on hover only.
- **On an accent surface** — inherits `--pe-text-on-accent`, handled
  automatically by a descendant rule.

---

## Space, shape, motion

Spacing runs on a scale built from a character cell, since the original game
drew on one. Use the `--pe-space-*` tokens; don't introduce intermediate
values.

**Radius is `0` or `2px` and nothing else.** A pill-shaped button breaks the
premise that this is drawn with instruments.

Motion is scarce. A page has at most one ambient animation — the game behind
the homepage, or the fog-of-war reveal everywhere else, both described below —
and interaction transitions are 120ms. `prefers-reduced-motion: reduce`
disables all of it.

---

## The signature: the graticule and the fog

`.pe-chart-ground` is a fixed, non-interactive layer holding the ruled grid of
a chart, masked by a radial gradient that slowly widens and narrows.

It is one element with one animation and no DOM per cell, and the mask is the
point rather than an effect: an explored region on a chart is exactly an area
where the drawing is visible and beyond which it is not. It is the game's
central mechanic used as the page's atmosphere.

Every page has it except the homepage. Keep it as the only ambient motion on
those pages. If a second one is ever added, this one stops being the signature
and becomes decoration.

### The homepage: a game in progress

`.pe-background-game` takes the graticule's place on the homepage only: the
same chart, ruled in hexes, with a pretend game of Empire playing on it (D-87).
It replaces the fog there and is never shown beside it. Pages where someone
reads or fills something in keep the graticule, because a moving game would
pull at their attention.

- **It stays behind the text.** Colors are mixed most of the way into
  `--pe-surface-base`, and a mask dims the map further where the text sits.
- **Its colors are the `--pe-background-game-*` tokens.** The four countries
  are told apart by tint. None of them is the visitor, so the allegiance colors
  don't apply, and none is magenta, since nothing there can be acted on.
- **Green means newly explored.** Printed charts tint the foreshore, the ground
  a falling tide uncovers, green (`--pe-palette-foreshore`). It is for this
  flash only and isn't a second accent.
- **Red means a battle**, on the hexes where it is fought.
- **A thin paper-colored hexagon marks where the news happened.** It closes in
  once as the headline appears, stays still, and fades. A nuclear strike's is
  larger and heavier, and is the one thing not dimmed behind the text.

### The map of a finished game

`.pe-world` is the same hex chart at full strength, because here it is what the
page is about (D-94). The finished game's page, the replay and forum embeds
share it, and `SliceRenderer` repeats its colors for GIFs.

- **Its colors are the `--pe-world-*` tokens**, mixed toward the page's surface.
  Shallow sea is paler. Land nobody owns is pencil gray, paler where the ground
  is richer, and stays quiet beside a country's.
- **A country's land takes its color**, brighter the more efficient it is and the
  more it holds. Letters turn from pale to dark where the land is bright. The
  viewer isn't one of the countries, so the allegiance colors don't apply, and
  none is magenta.
- **Color is never the only signal**: countries are named in the sea beside
  their land, in the list under the map and in each sector's hover text.
- **Green flashes for land newly claimed and red for land that changed hands**,
  as on the homepage. It moves only when someone presses Play.

---

## What not to do

- **No CRT costume.** No scanlines, glow, text-shadow, flicker, or curvature.
  This is the single easiest way to make the design look like a novelty.
- **No pure white or pure black.** Both are outside the palette.
- **No drop shadows.** Depth is luminance. A shadow makes this a generic dark
  dashboard.
- **No second accent color.** If something needs to stand out and magenta is
  taken, the answer is hierarchy or space, not a new hue.
- **No literal values in components.** Add a token.
- **No allegiance color used as an accent**, or vice versa. See above.
- **No radius above 2px.**
- **No light theme.** A lit chart is a different artifact, not this one in
  another mode. If that ever needs revisiting it is a redesign, not a
  variable swap — the palette's meaning depends on being read in the dark.
- **Don't remove focus outlines.** `:focus-visible` is set once, globally.

---

## Open items

- **Fonts load from Google.** That is the one third-party request the site
  makes; everything else is served from the origin or from
  `assets.playempire.net`. Self-hosting both families to R2 would remove it —
  see the `r2-upload` skill.
- **The play page's map has no visual language of its own yet.** Terrain, unit glyphs,
  and the character grid itself need their own pass once the game exists. The
  tokens here are meant to be the input to that, not a substitute for it.
