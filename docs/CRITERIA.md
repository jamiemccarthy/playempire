# Playempire — criteria

How we know each rule in `ONTOLOGY.md` holds. Three kinds of row:

- **R** — rules, checked by specs.
- **U** — what a person sees on the page.
- **X** — outcomes only playing can tell.

**The Instrument column is the row's status**, one of exactly four forms:
`automated` (specs exist and run in `bundle exec rake rspec:claude`),
`manual — <what a person checks>`, `not yet covered`, or `retired` (the ID is
never reused).

**Linking specs to rows.** Specs stay in the ordinary Rails layout
(`spec/models/`, `spec/requests/`, `spec/gateway/` and so on). A spec that
checks a rule carries a comment naming the row, `# R-24`, on its `describe` or
`it`. A spec checks exactly one rule; a walkthrough that touches several is an
integration spec and names none. The individual cases live in the specs, not
in this table. `spec/docs/criteria_coverage_spec.rb` fails when the comments and this
table disagree.

---

## R — rules

### Gateway

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-1 | a server greeting and OK replies | **log in** sends `client`, `options utf-8`, `coun`, `pass`, `play` in that order; a refusal names the step and never the password | automated |
| R-2 | raw server lines | base-36 IDs read; unknown IDs treated as output; shift-out/shift-in decoded into highlighted runs; tabs expanded to 8 columns; other control characters dropped; command-prompt text parsed into minutes and BTUs | automated |
| R-3 | output then a prompt; a flash or inform mid-command | output is posted once, at the prompt, with the prompt described; flash and inform are posted immediately | automated |
| R-4 | input lines; `C_REDIR`, `C_PIPE`, `C_EXECUTE` from the server | a newline or control character is refused; `>` or `\|` is refused at a command prompt and allowed at a question; redirect and pipe requests are refused with an interrupt; execute is refused for any unregistered path | automated |
| R-5 | a line whose first word is an intercepted command, at or above its minimum abbreviation | answered locally with a sentence saying where the feature went; nothing sent to Empire; the session stays at the command prompt; shorter prefixes are forwarded | automated |
| R-6 | a password-bearing deity `edit c …` | none of its output reaches the handler or a synchronous caller, before or after any question it asks | automated |
| R-7 | trace on | `pass`, `add` and `edit c … r` lines show `<password>`; answers to a silenced command's questions are withheld and marked | automated |
| R-8 | two callers on one session | one line in flight; a second caller waits up to `wait_timeout`; **run** waits for a command prompt and gets 423 at once if a question is open; a reply never reaches a caller it doesn't belong to | automated |
| R-9 | an open for a (game, country) already held | the existing session is returned; a closed session is forgotten; sessions are keyed per game | automated |
| R-10 | sessions idle at a command prompt | **keepalive** sends `version` silently to each, and to none that are busy | automated |
| R-11 | requests to the gateway API | no or wrong secret → 401; unknown session 404, refused input 422, bad login 502, timeout 504, open question 423, sanctuary 409, bad JSON 400; deity endpoints 403 for a non-deity session | automated |
| R-12 | a game name | the gateway asks Rails for its endpoint once, caches it, and asks again after a failed connect | automated |
| R-13 | an internal request | without the shared secret → 401; rack-attack exempts `/internal/` only when the secret is present | automated |
| R-14 | captured `xdump` output | records parsed (including `\040` and `\134` escapes); the table layout is fetched, never hard-coded; symbol tables and bitsets decode to names; `-1` decodes to nil; deity and player record shapes are both read; `passwd` is absent from every decoded record | automated |
| R-15 | captured `map` / `bmap` grids | cells read with x from the header (sign worked out from a dash or zero column, else from direction) and y from the row label; highlighted cells marked; blanks omitted | automated |
| R-16 | owned, sighted and remembered inputs for the same sector | the composite takes owned over sighted over remembered, and invents or drops no sector | automated |
| R-17 | a sanctuary country asks for its map or nation | refused before `map` or `bmap` is sent; 409; Rails sends the player back to play with the instruction to `break`; more than the map/nation limit per minute is refused | automated |
| R-18 | a country with no units of a kind | **nation view** skips that kind's `-chr` read; unit types are joined to names for the kinds it has | automated |

### Games

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-19 | a set of game options | invalid options raise with every problem named; the container environment, econfig and `Game` attributes carry the same world size, ETUs per update and BLITZ; `max_btus` reaches all three | automated |
| R-20 | options with and without `starts_at` / `ends_at` | **render schedule** produces the three shapes; times in `YYYY-MM-DD HH:MM` UTC | automated |
| R-21 | create-game options | a `pending` row, the three config files, a labeled container with limits, a wait for "Listening on", setup enqueued; a duplicate name refused | automated |
| R-22 | container manager calls | create uses only the fixed template (image, mounts, limits, label); list parses status to `running` / `exited`; missing container → `NotFound` | automated |
| R-23 | a booted world | **set up game** stores the deity password before sending it; creates each missing country with `add` and `newcap`; a question mid-command raises `Interrupted` with the password redacted; logs in as every country; goes `running`, or stays `pending` with start and reminder jobs scheduled; a second run refuses | automated |
| R-24 | country attributes | name ≤ `Country::NAME_LENGTH`, allowed characters, unique in the game, not `POGO` in any case; number in `Country::NUMBERS`; one country per user per game; password generated on create | automated |
| R-25 | a claim | the lowest unclaimed country is taken with `SKIP LOCKED`; the name is checked locally, then renamed on the server, then logged in under; only then is the row written; Empire's refusal text becomes the reason; nothing is written on failure | automated |
| R-26 | a rename request | refused with the flag off; once per country; same server-first order | automated |
| R-27 | reservations | name rules as R-24 and unique against countries and active reservations; one active per user per game; only a pending game; refused when full; cancel stamps `cancelled_at` | automated |
| R-28 | a pending game with reservations | **remind** mails each active, unreminded reservation once before `starts_at`, and none after | automated |
| R-29 | `starts_at` reached | **start game** claims a country for each active reservation, skips failures, sets `running`; does nothing for a game that isn't pending or isn't due | automated |
| R-30 | deity `xdump game` and `xdump updates` output | **refresh status** writes `turn` and `next_update_at`; skips games that aren't running | automated |
| R-31 | a running game with an ending rule | `scheduled` finishes after `ends_at` and not before; `last_standing` finishes when at most one country holds sectors, never for a one-country game, reading the decoded tables; `admin_declared` is never finished by the evaluator | automated |
| R-32 | `finish!` | sets status, time, reason and standings together; raises if already finished | automated |
| R-33 | labeled containers and game rows | **reconcile** reports orphaned containers, missing containers and status mismatches, and changes nothing | automated |

### Output, play and history

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-34 | an output payload | unknown kinds refused (422); appended to the transcript; prompt replaced; open-question line added at a question and removed at the answer or next prompt; an inform to a muted player is dropped | automated |
| R-35 | payloads for a country | **scrollback** gets the plain text of each; a sweep moves `recent` into the gzipped archive past `Scrollback::SWEEP_THRESHOLD` and leaves smaller rows alone | automated |
| R-36 | a batch with the sanctuary-break line | `broke_sanctuary_at` stamped once; other output ignored | automated |
| R-37 | commands sent on a player's live session | each forwarded or intercepted command journaled once with a password-free line and its output; silenced commands, keepalives and answers to questions are not; a repeated key is a no-op; `turn` stamped from the game | automated |
| R-38 | play input | empty line ignored unless a question is open; `name` with a masked word refused; command echoed, or an answer shown on its question's line; strict and relaxed limits per country, only at a command prompt | automated |
| R-39 | typed command words | `EmpireCommandLimit.for` matches each limited command by prefix from its minimum abbreviation, and nothing shorter | automated |
| R-40 | snapshots across turns | first and every `FULL_INTERVAL`th are full, the rest deltas; reconstruct(turn) equals the captured world at that turn; no `passwd` stored; one per (game, turn); the capture job runs once per update | automated |
| R-41 | snapshots and journal | **read world at a time** returns the last snapshot at or before the time and the commands after it; at a turn, that turn's commands | automated |
| R-42 | a viewer and a game | snapshots, timeline, slices and forum embeds are visible when finished or to an admin; otherwise 404 or literal text | automated |

### Communication

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-43 | a message of each kind | reaches exactly its audience (allies read from relations); blocked pairs dropped silently; nothing stored when nobody is left; deliveries fixed at send | automated |
| R-44 | a delivered message | each recipient except the sender and muted players gets an arrival line and a new unread count | automated |
| R-45 | blocks | either direction blocks both ways; no self-block; global across games | automated |
| R-46 | a report | body and author copied at report time; survives the original being deleted | automated |
| R-47 | text and word lists | replaceable words masked only when the reader's switch is on; serious always; masks keep length; stored text unchanged; serious words recorded once per distinct word | automated |
| R-48 | a `name` command | refused when the name would be masked; `~` allowed; other commands untouched | automated |
| R-49 | the forum | read signed out, post signed in; Markdown sanitized; blocks, masking and serious matches apply as for messages | automated |
| R-50 | game reference tokens | well-formed tokens parsed; unresolvable or invisible ones left as literal text, never an error | automated |
| R-51 | a slice request | one row per key; rendered once in a job; a missing turn draws a blank frame; served only under R-42 | automated |

### Backups

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-52 | container logs after an update was due | no `empire-backup` line, or a `failed` one, raises an alert; a fresh `ok` doesn't | automated |
| R-53 | a newest archive | uploaded once to `backups/<game.id>/`; older objects pruned to the keep count | automated |
| R-54 | an update | the hook writes an archive, prints `empire-backup ok`, and the update completes even when archiving fails | manual — after an update, the container log shows `empire-backup ok` and the turn advanced |

### Site and admin

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-55 | requests while the launch flag is off, and to `/admin` | non-admins: `/` is the coming-soon page and other paths 404; admins and development pass; `/admin/*` and `/admin/jobs` 404 for non-admins | automated |
| R-56 | admin game actions | create renders errors on bad options; start and stop drive the container; destroy removes container and row together, even when the game has history; nations shows no `passwd`; schedule edit writes then reloads | not yet covered |
| R-68 | the games list and a game page | pending (set up), running and finished games listed; a finished game's page readable signed out, others redirect to sign in | automated |

### Help

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-57 | the command table | 183 commands with form, cost and permit bits, generated from the pinned source | not yet covered |
| R-58 | a typed prefix and a country's state | resolves as `comtch` does against only the commands that country can see; `x` → `xdump`; deity commands invisible to players | automated |
| R-59 | every command form | parses into ordered arguments with optional and repeatable flags; every placeholder has a glossary entry | automated |
| R-60 | the help endpoint | never contacts Empire; `info`/`help <topic>` returns that manual page; otherwise arguments with the next one marked | automated |
| R-61 | typed argument words | each checked by the server's own rule for its kind; a word still being typed checked only as a prefix; unknown kinds unchecked | automated |
| R-62 | the prompt catalog | every sample translates or names why not; the catalog matches the C source when the checkout is present | automated |
| R-63 | the manual | every `.t` page parses with no unhandled marker; every see-also and inline link resolves to a page or subject page | automated |
| R-64 | a route string from an origin | the Ruby and JavaScript walks land on the same sectors; `h` stops, `v` and `m` are skipped | automated |
| R-65 | typing and clicking on the play page | coordinates highlight; a route draws from the last coordinate; a click fills a sector argument only | automated |
| R-66 | a typed move route | the first step the server would refuse is marked; the mobility estimate matches the server's charge for the same sectors | manual — compare against the server's answer for the same move in the dev game |
| R-67 | Tab in the command field | completes the first word only from the commands this country can see | automated |

### Invariants

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-78 | every path a password could take | no Empire password appears in an output payload, broadcast, scrollback, journal row, trace, log line, snapshot or decoded record | automated |
| R-79 | player-facing controllers | read only through the player's own session; deity endpoints refuse non-deity sessions | automated |

### Decided, not built

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-70 | a player wanting a country | countries are taken only by reserving before the start; `/claim` is refused for running, pending and finished games | not yet covered |
| R-71 | two callers needing one game's deity session | the second waits for the first to finish and close; neither can close the other's session | not yet covered |
| R-72 | a running game with an ending rule | evaluated once per update interval without anyone asking | not yet covered |
| R-73 | admin stop and start | stop sets `stopped`; start returns to the previous status | not yet covered |
| R-74 | create game in production | an app-created container gets its config files and runs on the production host | not yet covered |
| R-75 | a clicked destination | the route comes from Empire's `bestpath` on the player's own session | not yet covered |
| R-76 | creating a game | capitals are stored in Postgres from the capital plan, with no per-game file path configured in the gateway | not yet covered |
| R-77 | an admin ending a game | finished with a reason, recorded with the admin's identity | not yet covered |

R-69 has not been assigned.

---

## U — readability

| ID | Criterion | Instrument |
|---|---|---|
| U-1 | The play page fits a 390px-wide screen as one stacked column with nothing cut off | manual — load `/games/:name/play` at 390px |
| U-2 | While a question is open, the Send area shows the running command, Empire's question, and its plain-English meaning, and the button reads Answer | automated |
| U-3 | Panes show real data on load, not a stuck "Loading…" | manual — load the play page against the dev game |
| U-4 | New UI uses only `--pe-*` tokens and the patterns in `docs/STYLEGUIDE.md` | manual — review against the styleguide |

## X — experience

| ID | Criterion | Linked | Instrument |
|---|---|---|---|
| X-1 | A first-time player gets through the `how-to-play-empire` first-session commands using only the page. Fails if they have to leave it in most of five tries | G-5, D-44, D-45 | not yet covered |
| X-2 | During play, output and arriving messages show up without a refresh. Fails if any of ten sampled commands needs a reload | G-4, D-4 | manual — play ten commands in the dev game |
| X-3 | Someone who wasn't in a finished game can follow what happened from its page and timeline | G-7, D-36 | not yet covered |

---

## Status (2026-10-17)

**Not yet covered**: R-56 (#43, #54), R-57 (#54), R-70 (#48), R-71 (#46), R-72 (#42), R-73 (#49), R-74 (#50), R-75 (#53), R-76 (#51), R-77 (#52), X-1, X-3 (no game has finished yet).

**Manual only**: R-54, R-66, U-1, U-3, U-4, X-2.

**Partial coverage** — `automated` rows whose specs miss part of the Expect
column:

- **R-6**: output a silenced `edit c <n>` prints *before* its first question is delivered. The spec covers only output after the answer. Bug, #41.
- **R-9**: two fresh opens for the same country at the same moment can open two sessions. Not specced, #54.
- **R-13**: the rack-attack exemption for `/internal/` with the secret isn't specced, #54.
- **R-14**: nothing checks that `-1` decodes to nil, #54.
- **R-17**: the per-minute limit on map and nation requests isn't specced, #54.
- **R-19**: `max_btus` isn't written into econfig, and no spec checks it. Bug, #44.
- **R-20**: nothing checks that `empsched` accepts the rendered files, #54.
- **R-23**: nothing checks that a game still pending after setup gets its start and reminder jobs, #54.
- **R-31**: the spec stubs the methods that read Empire, so the real reading is untested. It sends raw `xdump nat *` (carrying passwords to Rails), its parser never reads a data line, and `last_standing` raises before deciding anything. Bug, #40.
- **R-33**: the reconciler is tested; nothing runs it (not in `config/recurring.yml`), #42.
- **R-35**: only some payload kinds are checked for their plain text, #54.
- **R-38**: nothing checks that the strict and relaxed limits apply only at a command prompt, #54.
- **R-40**: "once per update" isn't tested. The capture waits for `next_update_at` to be in the past, which the status refresh moves forward within a minute of each update. Suspected bug; check production's snapshot count against the turn, #45.
- **R-45**: "global across games" isn't specced, #54.
- **R-52**: the same timing doubt as R-40 applies to freshness alerts, #45.
- **R-60**: nothing asserts that the help endpoint never contacts Empire, #54.
- **R-64**: only the Ruby walk is specced; nothing compares the JavaScript walk with it, #54.
- **R-67**: the browser spec doesn't check that commands the country can't see are left out of completion (the Ruby resolver's spec does), #54.
- **R-78**: two known holes, the ones in R-6 and R-31.
- **R-79**: specs check that the map, nation and play pages open the country's own session; nothing checks the rule across every player controller, #54.
