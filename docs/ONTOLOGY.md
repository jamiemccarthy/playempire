# Playempire — ontology

The implementation reference: what exists, what each thing carries, how things
relate, the rules, and the interface between the parts. It describes the code
as it is now. Why each choice was made is in `RATIONALE.md`; how to tell each
rule holds is in `CRITERIA.md`; how it got here is in `ARCHITECTURE_LOG.md`.

Cite stable IDs (`G-2`, `D-13`, `R-24`), never section numbers. Rules are named
in bold so they can be cited by name too ("the **claim country** rule").

**Tags**

- **[D]** decided by Jamie.
- **[P]** proposed by Claude, waiting for review. Never treated as a rule.
- **[T]** a tunable number. Its value lives in the code constant named in the Numbers table, and the docs refer to it only by that name.
- **[D, unbuilt]** decided but not in the code yet. Each has a `not yet covered` row in CRITERIA.
- **Serves:** which goal (G-n) or quality an entity or rule exists for.

Empire's own terms (sector, BTU, ETU, update, sanctuary, deity, `xdump`) are
defined in the `empire-server` skill's glossary. The game's rules belong to
the Empire server; this document covers the web port around it.

---

## 0. Purpose [D]

Wolfpack Empire 4.4.1, the real server unmodified, playable in a browser by
people who have never used a terminal client. The world moves live, and
nothing is hidden or revealed beyond what the game itself would show.

**What a player should feel**

- **Authentic** — it is really Empire: its rules, the questions it asks, its fog of war.
- **Live** — output, messages and updates arrive without a refresh.
- **Approachable** — a newcomer can find out what a command wants and what a question means without leaving the page.

**Goals, in priority order**

- **G-1 Secrets stay secret.** No Empire password, a country's or the deity's, reaches a browser, a log, the transcript, the command journal, a snapshot, or any Rails object other than its encrypted column.
- **G-2 Fog of war holds.** A player sees exactly what Empire shows their own country. Deity data never feeds a player's view, with one exception: the game clock (the turn and the next update), which the deity session reads and every player is shown, as Empire shows every country the same clock. A running game's history is visible only to admins.
- **G-3 Real Empire, unmodified.** Game mechanics come from the server. The app adds presentation and help around them and doesn't reimplement or override them. A game can differ from another only in Empire's configuration options (D-72), never in the server's code.
- **G-4 Live.** Output, messages and the side panes update without reloading the page.
- **G-5 Approachable.** The manual, the help pane, plain-English questions, and the map wired to the command line.
- **G-6 Safe to talk.** Free text between players is stored in Rails, where it can be moderated.
- **G-7 Games have a history.** Finished games can be replayed, cited and embedded.
- **G-8 Run cheaply by one person.** Many games, created from a browser, backed up, on one small VM.

**When goals conflict**, the lower number wins. G-1 and G-2 are first because
a leak can't be undone.

**Non-goals for now**: deciding who has won a game while it runs (every other
country without a capital it can rebuild, surrender, and the like), though a
future game may; players choosing their
starting country; an LLM moderation pass; the costed in-game rename; the auth
features the `rails-authentication` skill leaves out (account deletion, change
email, 2FA and the rest).

---

## 1. Entities

### 1.1 The processes [D]

*Serves: G-1, G-2, G-3.*

| Process | What it is | Talks to |
|---|---|---|
| Rails (`web` role) | the website, the database, the jobs | the gateway, over HTTP |
| Gateway (`gateway` role, `bin/gateway`) | plain Ruby, no Rails loaded; holds the TCP connections to Empire | Rails over HTTP; each game's Empire server over Empire's line protocol |
| Empire server (one container per game) | `emp_server` from the public `ghcr.io/jamiemccarthy/empserver` image, with its own data volume | nothing but the gateway |
| Game-containers service (`game-containers` role, `bin/game-containers`) | plain Ruby, no Rails loaded; the only process with the Docker socket; creates, runs and removes game containers | Rails over HTTP; Docker |

Rails never speaks the line protocol, never reads a game's data volume, and
has no Docker access: it asks the game-containers service (`ContainerManager`).

### 1.2 Game

*Serves: G-8.* Table `games`.

| Field | Type | Notes |
|---|---|---|
| `name` | string, unique | `[a-z0-9][a-z0-9-]*`; used in URLs and gateway paths; `to_param`. On create only: a length in `Game::NAME_LENGTH`; not in `Game::RESERVED_NAMES` once hyphens and digits are removed; no part beginning with a word on either moderation list (`Masking.listed_prefix?`) |
| `status` | string | one of `Game::STATUSES`: `pending`, `running`, `stopped`, `finished` |
| `status_before_stop` | string, nullable | `pending` or `running` while the game is `stopped`, so **admin start** can restore it; nil otherwise |
| `world_x`, `world_y` | integer > 0 | world size; written into the game's econfig |
| `etu_per_update` | integer > 0 | written into econfig |
| `max_btus` | integer > 0 | written into econfig as `max_btus` |
| `update_minutes` | integer > 0, nullable | the schedule's repeating interval; shown to players as the update frequency, in minutes under an hour and in hours from there up (when nil, shown as "every <`etu_per_update`> ETUs"); kept in step by **edit schedule** |
| `blitz` | boolean | econfig `BLITZ`; always written out explicitly |
| `settings` | jsonb object | free-form settings that change how the game plays (D-72), read through a method per key that names its default. `uses_food` (`uses_food?`, false when absent): econfig `NOFOOD` (0 when true, 1 when false), always written out (D-71); whether anyone can starve. `sectors_per_country` (`sectors_per_country`, 34 when absent, which every game had before it was a choice): the land each country was given when the world was built (D-86). `mountain_percent` (0 when absent), `coast_percent` (10), `islands_per_country` (2), `island_size` (2): how that land was shaped (D-95), read through `country_land`, a `CountryLand`, and `coast_percent`. `opens_utc_hour`, `closes_utc_hour` (`play_hours`, a `PlayHours`; around the clock when absent): the whole hours UTC between which the game is open each day (D-91) |
| `starts_at` | datetime, nullable | first scheduled update; the countdown and reminder time come from it |
| `ends_at` | datetime, nullable | the schedule's `until`; used by the `scheduled` ending rule |
| `reminder_offset_minutes` | integer ≥ 0 | how long before `starts_at` the reminder mail goes out |
| `ending_rule` | string, nullable | one of `Game::ENDING_RULES`: `scheduled`, `last_standing`, `admin_declared` |
| `ending_checked_turn` | integer, nullable | the last turn `last_standing` read the world for |
| `finished_at`, `ending_reason`, `standings` | datetime, string, jsonb | written together by the **finish game** rule; `standings` is the **final standings**, nil when neither the world nor a snapshot could be read |
| `idle_warned_at` | datetime, nullable | when **evaluate ending** last warned that the game is idle; counts only while no command is newer (D-90) |
| `finished_by_id` | FK to users, nullable | the admin or the creator who declared the game finished; nil for an evaluator's ending |
| `created_by_id` | FK to users, nullable | the admin or player who created the game (D-85); nil for games created before it was recorded |
| `deity_locked_until`, `deity_lock_token` | datetime, string, nullable | the per-game deity session lock (**one deity-session user at a time**); both nil when free |
| `turn`, `next_update_at` | integer, datetime, nullable | cached from the deity session by the **refresh status** rule; `next_update_at` is always the update still to come |
| `last_update_at` | datetime, nullable | when the latest update ran, set by **refresh status** when the turn advances |
| `backup_uploaded_at` | datetime, nullable | stamped by **upload to R2** after each upload; read by **admin anomalies** |
| `set_up_at` | datetime, nullable | stamped when the **set up game** rule completes |
| `deity_password` | encrypted text | the replacement for Empire's compiled-in `peter`; nil until setup |
| `empire_host`, `empire_port` | string, integer | where the gateway connects; set by `GameProvisionJob` with the container; when empty, `config.x.empire_default_host` (127.0.0.1 in development, none in production) and 6665 |
| `container_name` | string, nullable | `playempire-game-<id>`; nil until `GameProvisionJob` creates the container |
| `server_image` | string, nullable | the image the game's container was created from, as Docker reports it; recorded by **reconcile containers**, so nil until the first run after the container exists (D-88) |

Has many: countries, game reservations, planned capitals, commands, messages,
world snapshots, slices, serious matches, container restarts, and reports
(kept with no game when the game is destroyed). Has one: **GameConfig**. The deity country (number 0,
`Game::DEITY_NAME` = `POGO`) has no row.

### 1.3 Country

*Serves: G-1, G-3.* Table `countries`. One per capital fairland placed; it
exists from setup, before anyone takes it.

| Field | Type | Notes |
|---|---|---|
| `game_id` | FK | |
| `number` | integer | `Country::NUMBERS` (1..99); unique in the game |
| `name` | string, at most `Country::NAME_LENGTH` | **the login credential**: Empire looks countries up by exact name; `Country.placeholder_name` (`Country<n>`) until taken |
| `empire_password` | encrypted text | `Country::EMPIRE_PASSWORD_LENGTH` characters from a base-58 alphabet; generated, never shown |
| `user_id` | FK, nullable | nil while unclaimed |
| `claimed_at` | datetime, nullable | |
| `capital_x`, `capital_y` | integer | from fairland's capital plan |
| `renamed_at` | datetime, nullable | set when the one free rename is used |
| `broke_sanctuary_at` | datetime, nullable | set the first time the server confirms `break` |
| `starvation_output` | text, nullable | what Empire printed for the country's last automatic `starvation` read (**warnings pane**) |
| `starvation_turn` | integer, nullable | the game turn that read was taken on |
| `starvation_read_at` | datetime, nullable | when it was read |
| `last_seen_turn` | integer, nullable | the game turn when the player last had the play page open (**while you were away**) |
| `last_seen_at` | datetime, nullable | when that was; messages and news are compared against it |
| `checklist_dismissed_at` | datetime, nullable | when the player dismissed the **first-session checklist**; set once |
| `sector_table_viewed_at` | datetime, nullable | when the player first scrolled the map pane to the end of the sector table (**first-session checklist**); set once |

### 1.4 GameReservation

*Serves: G-8.* Table `game_reservations`. A player's seat in a game that
hasn't started, holding the country name they want.

| Field | Type | Notes |
|---|---|---|
| `game_id`, `user_id` | FK | |
| `country_name` | string | same rules as `Country#name`, unique in the game across countries and active reservations |
| `reminded_at` | datetime, nullable | set when the reminder mail is sent |
| `cancelled_at` | datetime, nullable | nil while active |

### 1.5 User (fields this design reads)

*Serves: G-6.* Table `users`. The auth design (signup, signin, sessions,
reset) is the `rails-authentication` skill; it isn't repeated here.

| Field | Type | Notes |
|---|---|---|
| `admin` | boolean | the only privilege level |
| `mask_language` | boolean, default true | whether the replaceable word list masks what this user reads |
| `pause_alerts` | boolean | the player's own "Pause alerts" setting: no tab-title count or browser notification for messages, flash or inform; the messages, the unread count and Empire's lines in the transcript are unchanged; hides no one (blocking is **block / unblock**) |
| `display_name` | string, nullable, unique ignoring case | the player's public name, shown as a forum author; set once by the player (**display name**) |
| `max_pending_or_running_games` | integer ≥ 0, default 2 [D] | how many games this user created may be pending or running at once (**player creates a game**); changed per user from the Rails console |

### 1.6 Gateway session (in memory only)

*Serves: G-1, G-4.* `Empire::Registry::Entry` plus `Empire::Session`. Lost
when the gateway restarts; Rails reopens on the next request.

| Field | Type | Notes |
|---|---|---|
| `id` | hex string | |
| `game`, `country` | string | country is the name the session logged in as |
| `deity` | boolean | a session logged in as `POGO` |
| `phase` | symbol | `connecting` → `login` → `playing` → `closed` |
| `awaiting` | symbol or nil | `:command` at a command prompt, `:argument` at a question, nil while a command runs |
| `prompt` | struct | minutes used and BTUs left, from the last command prompt |
| `running_command` | string | first word of the running command line only (the rest may carry a password) |
| `question` | string | the open question's text, while `awaiting == :argument` |
| `@discard_reason` | symbol or nil | set when a command starts if its output must be thrown away (`:password`, `:requested`) |
| `@waiting` | queue or nil | the synchronous caller this session's next reply belongs to |
| `@pending_journal` | hash or nil | the command in flight, waiting to be paired with its output |
| `@journal_seq` | integer | per-session command counter; restarts at 0 with the gateway |
| `opened_at` | time | when the registry opened the session (on `Registry::Entry`) |

### 1.7 Output payload

*Serves: G-4.* JSON the gateway posts to Rails, one per command or per
asynchronous message, under an `output` key. Only a player's session posts: a
deity session's handler drops everything (`OutputHandler.for`, `R-136`), and
Rails reads the deity's output from each command's own reply.

| Field | Notes |
|---|---|
| `kind` | `batch`, `flash`, `inform`, `exit` (from the gateway); `echo`, `answer` (added by Rails for the player's own input); `refused` (from either: the gateway refusing a line, or Rails refusing input before it is sent). A `refused` payload goes to the **command status line**, never the transcript |
| `lines` | `[{kind:, runs: [{text:, highlight:}]}]`, highlighting already decoded, tabs expanded |
| `prompt` | `{type: "command", minutes:, btus:}` or `{type: "argument", text:, command:}` |
| `journal` | `{sequence:, command:, issued_at:, intercepted:}`, on a batch that ends a journaled command |
| `text`, `reason`, `detail` | for flash, inform, exit, refused |

### 1.8 History

*Serves: G-7.*

**Command** (`commands`): one command a player ran.

| Field | Notes |
|---|---|
| `game_id`, `country_id`, `sequence` | unique together |
| `command` | the line with any password replaced by `<password>` |
| `output` | gzipped JSON of the batch lines |
| `issued_at`, `turn` | turn stamped from `games.turn` on arrival |
| `kind` | `command` (sent to Empire) or `intercepted` (answered by the gateway) |

**WorldSnapshot** (`world_snapshots`): the world at one turn.

| Field | Notes |
|---|---|
| `game_id`, `turn` | unique together |
| `kind` | `full` or `delta` |
| `data` | gzipped JSON: full = every record of `WorldSnapshot::TABLES`; delta = per table, `key → record` or `key → null` for removed |
| `captured_at` | |

**Scrollback** (`scrollbacks`): one per country. `recent` (plain text since
the last sweep) plus `archive` (gzipped older text) and `archived_bytes` (the
size of `archive` unzipped). The text only grows, so a byte offset into it, a
**position**, always names the same place.

**Slice** (`slices`): an animated GIF of a window of a game over a turn
range. Key `(game, centre_x, centre_y, size, turn_from, turn_to)` is unique; the
file is an Active Storage attachment, kept under `Slice::FOLDER`, which names
the look it was drawn in. A post asks for one with a `sector` reference.

### 1.9 Communication and moderation

*Serves: G-6.*

| Entity | Fields | Notes |
|---|---|---|
| Message | `game_id`, `sender_id` (Country), `kind` (`direct`, `announce`, `wall`), `body`, `addressed_to` (country names) | body is stored exactly as written; `addressed_to` holds the names a direct message was sent to, including any a block dropped, and is empty for the other kinds |
| MessageDelivery | `message_id`, `recipient_id` (Country), `read_at` | one per recipient, created at send time, never added or removed afterwards |
| Block | `blocker_id`, `blocked_id` (User) | either direction blocks both ways; global across games |
| Report | `reporter_id`, `reportable` (Message or ForumPost), `game_id` (nullable), `body`, `sender_name`, `resolved_at` | body and sender copied at report time |
| SeriousMatch | `recordable` (Message, Command, ForumThread or ForumPost), `game_id` (nullable), `word`, `resolved_at` | one per distinct serious word in the text |
| Word | `kind` (`replaceable`, `serious`), `word` | edited by an admin in the console; starts empty |
| ForumCategory, ForumThread, ForumPost | name; title, author, category; body, author, thread | titles and posts record serious matches like messages |

### 1.10 Setup-only state

*Serves: G-8.* Used while creating a game, then not read again.

- **GameOptions**: name, world size, `etu_per_update`, `max_btus`, `blitz`, `uses_food`, `update_minutes`, `num_countries`, `sectors_per_country`, `mountain_percent`, `coast_percent`, `islands_per_country`, `island_size`, `opens_utc_hour`, `closes_utc_hour`, `starts_at`, `ends_at`, `ending_rule`, `reminder_offset_minutes`. Defaults are `GameOptions::DEFAULTS`. Renders four things: the container environment, fairland's arguments, the econfig file, and the `Game` attributes; `uses_food`, `sectors_per_country`, the four that shape the land and, for a game not open around the clock, the two hours go into the game's `settings`. `update_minutes` reaches the container, the schedule and the `Game` row.
- **Capital plan**: table `planned_capitals` (`game_id`, `number`, `x`, `y`; unique per game and number), one row per capital fairland placed. Copied once, when the game is created, from the `newcap_script` fairland writes into the game's data volume, since nothing else records the placements (`CapitalPlan.parse` takes the coordinates and ignores the script's placeholder passwords). **Set up game** reads it; after that the capitals are on `countries` too.
- **Config volume**: `<name>-config`, holding `econfig`, `ship_types` and `schedule`, mounted read-only into a container the app creates. `ContainerManager#write_config` fills it from a short-lived container; **edit schedule** reads and rewrites the schedule the same way. `ship_types` is `config/empire/ship_types`, the same for every game: Empire's ship table without the type D-84 leaves out, named by econfig's `custom_tables`.

### 1.11 Generated reference data

*Serves: G-5.* (`R-174`). Made from Empire's source by `bin/rails
empire_files:generate` (`EmpireFiles`), at the commit the server image is built
from. Git ignores every one (D-2). `bin/setup`, CI and the Docker build make
them, and the app doesn't boot without them.

| Data | Where | Read by |
|---|---|---|
| Command table (183 commands: name, form, cost, permit bits) | `config/empire/command_table.json` | `EmpireCommands::CommandTable` |
| Questions (every one a player can be asked) | `config/empire/prompt_questions.json` | `EmpireCommands::PromptCatalog`, for specs and `bin/empire-prompts` |
| Ship types (D-84) | `config/empire/ship_types` | `GameOptions#ship_types_content` |
| Sector types: number, map character, name | `config/empire/sector_types.json` | `EmpireSectorTypes`, for maps of finished games |
| Manual pages | `app/views/manual/pages/` | `ManualController` |

Hand-written alongside: the placeholder glossary (`EmpireCommands::Glossary`),
the prompt translations (`EmpireCommands::PromptTranslator`), the example values
for the questions (`lib/empire_commands/prompt_examples.yml`), the text the
manual leaves out (`config/empire/manual_removals.yml`), and the manual overlays.

### 1.12 Game container

*Serves: G-8.* Outside the app. One per game, named `playempire-game-<id>`,
created by the game-containers service (`GameContainers::Docker`) with label `empire.game_id`, volumes `<name>-config`, `<name>-data` and `<name>-backup`, `--restart unless-stopped`, memory and CPU limits, and `GameContainers::Docker::SECURITY_OPTIONS`. The game image is built on an empty base and holds only Empire's programs, the C libraries they load, and `empire-backup`, which is also its `/bin/sh`; it has no shell and no other tools (`R-88`). It runs as the unprivileged user `empire` (uid 10001), which owns the data and backup directories. The short-lived helpers that write and read volume files run a separate tools image, which has a shell, as the same uid, with the volume at `/volume`. With `EMPIRE_CONTAINER_NETWORK` set (production: `playempire-games`) it joins that network and the gateway connects by container name; without it (development, gateway on the host) it publishes 6665 on 127.0.0.1 at `GameContainers::DEV_PORT_BASE` + the game's id. `.kamal/hooks/pre-app-boot` pulls `GameContainers::Docker::PRODUCTION_IMAGE` and the tools image on every deploy (`R-86`).

**ContainerRestart** (`container_restarts`): the container's crash history,
which Docker itself doesn't keep (**admin weekly summary**, D-73).

| Field | Notes |
|---|---|
| `game_id` | FK |
| `restart_count` | Docker's restart count for the container when this row was written |
| `restarts` | how many of those are new since the game's previous row; all of them when the count went down |
| `created_at` | when the reconciler saw the change |

**GameConfig** (`game_configs`): copies of the files on the game's config
volume, for rebuilding a game whose volume is gone (D-89). One row per game,
with the game's id as its primary key.

| Field | Notes |
|---|---|
| `game_id` | primary key, and FK |
| `econfig`, `ship_types`, `schedule` | text, nullable: each file's contents; null for a file the volume doesn't have, as `ship_types` is for a game from before D-84 |

`GameConfig.write` writes files to the volume and then stores them, and
nothing else in the app writes a game's config. `R-162`.

---

## 2. Invariants

Each is checked by the CRITERIA row named.

- **No Empire password leaves the gateway except to log in** (G-1). Country and deity passwords travel Rails → gateway in the open-session request and gateway → Empire in `pass`, `add` and `edit c … r`. Nothing else: not in output payloads, the transcript, the scrollback, the journal, the trace, a snapshot, or a decoded record. The Empire server itself logs the password of a refused login and, when it crashes, the last commands typed; Vector withholds both before the lines leave the VM (`.kamal/hooks/post-deploy`). `R-78`.
- **A country's `name` in Postgres is the name Empire has** for that country number (G-3). Rename on the server first, confirm by logging in, then write the row. `R-25`, `R-26`.
- **Player views come only from that player's own session** (G-2), apart from the game clock G-2 names. Deity-only gateway endpoints refuse a non-deity session. `R-79`.
- **History is visible only when finished or to an admin**, through one predicate, `Game#history_visible_to?` (G-2, G-7). A forum page shows a finished game's only, to everyone. `R-42`, `R-50`.
- **One line in flight per session**, and a synchronous reply never reaches a caller it doesn't belong to. `R-8`.
- **At most one session per (game, country)** in the gateway; a second open returns the first. `R-9`.
- **A country belongs to at most one user per game; a user has at most one active reservation per game.** Unique indexes `(game_id, user_id)` on countries, and partial `(game_id, user_id) WHERE cancelled_at IS NULL` on reservations. `R-24`, `R-27`.
- **A country name is at most `Country::NAME_LENGTH` characters, ASCII letters and digits in words separated by single spaces, starting with a letter (`NameFormat::PATTERN`), unique in its game, and not `POGO` in any case.** What a player types is squished first. Every line that carries a player's country name to Empire puts it in double quotes, which Empire's `parse()` strips, so a name with a space arrives as one argument. `R-24`, `R-1`, D-70.
- **A message's recipient set is fixed when it's sent, and never includes a country whose player is blocked either way with the sender's.** `R-43`.
- **Stored text is never altered.** Masking happens only at render. `R-47`.
- **One snapshot per (game, turn)**; reconstructing turn *t* means the nearest full snapshot at or before *t* plus every delta after it, in order. `R-40`.
- **In production a game container shares a network with the gateway and nothing else**, and that network has no route off it (G-1). Rails, the game-containers service and kamal-proxy are on the `kamal` network, which game containers never join; `.kamal/hooks/pre-app-boot` creates the games network with `--internal` and with no host address on its bridge. `R-85`.
- **The game image holds no shell and no program but Empire's own and its backup** (G-1). Its `/bin/sh` runs only the backup. `R-88`.
- **Only the game-containers service has Docker access**, and it manages game containers and nothing else (G-1). It takes a game id and checked data, never an image, mount, network or capability; only the web role shares its secret; it returns no container's environment. `R-89`.
- **Every container the game-containers service runs, game or helper, runs unprivileged** (G-1): as the image's `empire` user, with no Linux capabilities, no way to gain privileges, a read-only filesystem outside its volumes, a process limit and no core dumps (`GameContainers::Docker::SECURITY_OPTIONS`). `R-87`.
- **The `Game` row, the container environment and the econfig agree** on world size, ETUs per update, maximum BTUs, BLITZ and whether the game uses food. `R-19`.
- **Status moves `pending` → `running` → `finished`.** `stopped` is entered from `pending` or `running` when an admin stops the container and left for the same status when they start it (`R-73`).
- **A `(game, country, sequence)` journal key is written at most once.** `R-37`.

---

## 3. Structure

### 3.1 Session state machine (gateway)

*Serves: G-3, G-4.* Output lines arrive as `<id in base 36> <text>`. What the
session does with each, from `Session#dispatch`:

| Server line | Meaning | Session does |
|---|---|---|
| `C_PROMPT` (6) | command prompt; text is `minutes BTUs` | `awaiting = :command`, clear `running_command` and `question`, end the batch |
| `C_FLUSH` (4) | a question mid-command | `awaiting = :argument`, `question = text`, deliver the batch so far |
| `C_DATA` (1), unknown IDs | output | append to the batch |
| `C_FLASH` (13), `C_INFORM` (14) | asynchronous message | hand to the output handler at once |
| `C_EXIT` (3) | server ends the session | `phase = :closed`; hand the text to the output handler, unless this side hung up with a notice (**shut down gateway**) |
| `C_EXECUTE` (12) | server asks the client to stream a file | refuse unless registered (none are) |
| `C_REDIR` (8), `C_PIPE` (9) | server asks the client to write a file or run a shell | refuse and interrupt |

Two control words go the other way: `ctld` (end of input) and `aborted`
(interrupt).

### 3.2 Game lifecycle

```
(admin or player create) ──► pending, no set_up_at
      │  set up game
      ▼
pending, set_up_at ──(starts_at reached)──► running ──(ending rule met / admin)──► finished
      └──(setup ends with no starts_at in the future)──┘
```

`stopped` is entered and left by **admin stop** and **admin start**, as the
status invariant says (`R-73`). The game's creator can end it from pending or
running (**creator ends a game**); a pending game ended that way goes straight
to finished, set up or not. A finished game stays finished.

### 3.3 The map, three tiers

*Serves: G-2, G-5.* What a player's map is made of, richest first:

| Tier | Source (player's own session) | Detail |
|---|---|---|
| owned | `xdump sect *` | every visible column of the sector |
| sighted | `map *` | one terrain character; others' sectors shown as `?` |
| remembered | `bmap *` | one character, possibly stale |

A sector takes its richest tier. Characters are decoded with `xdump sect-chr`.
Running `map` or `bmap` writes to the player's map memory on the server, so it
is never run on a timer.

### 3.4 Moderation lists

| List | Masks | Switchable | Recorded |
|---|---|---|---|
| replaceable | yes, with Xs of the same length | per reader (`mask_language`) | no |
| serious | yes, always | no | a `SeriousMatch` per distinct word, in the same transaction as the text |

They apply to everything a player types that someone else can see (D-41):

| Text | What happens |
|---|---|
| message, forum post, thread title, typed command and what it printed (in the replay and in a forum embed) | masked for each reader (**mask**) |
| message, forum post, thread title, typed command | serious words recorded (**record serious match**) |
| display name, game name, country name, ship name | refused if any word of it begins with a word on either list |
| a creator's reason for ending their game | refused if either list would mask it |

A player's own transcript and command history show what they typed as it is.

### 3.5 Game references (forum)

`[[game:NAME|KIND:TARGET|OPTION|OPTION]]`, with KIND one of `sector:X,Y`,
`unit:TYPE:UID`, `command:COUNTRY:SEQ` (COUNTRY may hold single spaces). The
options can be left out, and go in either order, each at most once:

- `turn:N`, the turn to show; without it, the last one captured. A `sector` also
  takes `turn:FROM..TO`, which animates it over those turns.
- `size:N`, for a `sector` only: how many rows the window has above and below its
  center, one of `WorldPicture::SIZES`; without it, `USUAL_SIZE`.

X and Y have at most four digits, other numbers six. A token that doesn't match
exactly, can't be resolved, or names a game that isn't finished stays as literal
text for every reader, admins included, and so does every reference in a post
after the first. The grammar is `GameReference::TOKEN`.

---

## 4. Rules

Pseudocode is the behavior, not the implementation. Status is [D] unless
marked.

### 4.1 Gateway

**open session** — *Serves: G-4.* `Registry#open`.
```
hold the (game, country) open lock         # a second open for it waits; other countries don't
existing = sessions[(game, country)]
return existing if existing alive          # never evict; Empire allows one connection per country
endpoint = resolver.resolve(game)           # asks Rails, caches; dropped on connect failure
connect; login; start a reader thread; remember the entry
journal_after given → journal_seq = max(journal_seq, journal_after), on the new or existing session
```
Rails passes `journal_after`, the highest `commands.sequence` it holds for the
country, whenever the play page or play input opens the session
(`EmpireSessionScoped`). The gateway's count lives in memory and starts at 0, so
without it a restarted gateway would reuse numbers Rails already holds, and
**record command** would keep the old row and drop the new command.

**log in** — *Serves: G-1, G-3.* `Session#login`.
```
expect C_INIT
client empgw/0.1 → options utf-8 → coun "<name>" → pass <password> → play
# a name holding a double quote → LoginError before coun is sent
# utf-8 before play, or highlighting arrives as high-bit bytes
any non-OK reply → LoginError naming the step, never the password
```

**send line** — *Serves: G-1, G-3, G-6.* `Session#send_line` / `#write_ready_line`.
```
refuse newline or control characters
wait (≤ wait_timeout) until a prompt is outstanding
if the caller passed the prompt it checked the line against and this one differs: refuse, send nothing
if awaiting == :command:
  refuse if a word starts with > or |, outside double quotes   # where Empire's parse() reads redirection
  if an interception matches the first word by prefix (≥ its minimum abbreviation):
    answer locally, journal it as intercepted, stay at the command prompt; send nothing
  running_command = first word
  discard_reason = :requested if silent, :password if a silence matches, else nil
  pending_journal = {sequence: ++journal_seq, command: redact(line)} unless discard_reason
else:                                       # an answer to the open question
  trace it only if discard_reason is nil
awaiting = nil; write the line
```

**run** (synchronous read for setup, admin and views) — *Serves: G-4.* `Session#run`.
```
wait (≤ wait_timeout) for no other synchronous caller
wait for awaiting == :command; if awaiting == :argument → AwaitingAnswer at once
claim the reply slot and write the line, atomically
pop the batch (≤ timeout) → CommandTimeout if none
```

**deliver batch** — *Serves: G-1, G-4.* `Session#deliver_batch`, at every prompt.
```
lines = decoded batch; clear batch
discarded = discard_reason
if command prompt: clear discard_reason; journal = pending_journal; clear it
lines = [] if discarded
if a synchronous caller is waiting: hand it {lines, prompt, discarded}
elsif question:     post batch to Rails  # a silenced command's question still arrives, with no lines
elsif not discarded: post batch (with journal) to Rails
```

**keepalive** — *Serves: G-4.* Every `EMPIRE_KEEPALIVE_SECONDS`, send
`version` silently to each session that is idle at a command prompt.

**shut down gateway** — *Serves: G-4.* `bin/gateway`'s exit hook,
`Registry#close_all(notice: RESTART_NOTICE)`.
```
for each session: hang up with the notice (send ctld), close the socket, forget it
the handler is told the notice, never Empire's "so long...", which may not arrive in time
```
A deploy restarts the gateway, so every open play page sees the notice. Its
next pane read or command reopens the session through **open session**, and
Empire's login then reports the previous connection's times.

**map view** — *Serves: G-2, G-5.* `SectorMapView.fetch(session)`.
```
sects = xdump sect *      # first: a sanctuary country is refused here, before map/bmap write anything
  refused → SanctuaryBlocked (409)
chr = xdump sect-chr *; sighted = map *; remembered = bmap *
composite(remembered < sighted < owned)
an owned cell carries its designation and, as new_char, the one it takes at the next update
  (Empire's newdes: `designate` on a sector 5% efficient or more changes only that)
```

**distribution view** — **[D]** *Serves: G-5.* (`R-129`, D-77). `DistributionView.fetch(session)`:
`xdump sect *`, then for each sector whose center (`xdist`, `ydist`) is another
sector, `bestpath x,y dx,dy`; at most `DistributionView::MAX_ROUTES` sectors.
A sector's center is itself until `distribute` sets another, and the update
distributes only from one whose center is elsewhere. Each route's `path` is the
letters ending in "h", or nil for no owned path or one cut short.

**nation view** — *Serves: G-5.* `NationView.fetch(session)`: `xdump country *`,
then for each of ship, plane, land, nuke: `xdump <t> *`, and `xdump <t>-chr *`
only if the first was non-empty, and `sstat *` if there are ships. Each unit carries its type's `type_name` and
`type_flags`, and a ship its type's firing range, `type_frnge`, and
`type_stats`: its places for planes, helicopters, extra-light planes and land
units, and its capacity for each item. A ship also carries `figures`, its own
speed, firing range and guns, read from `sstat`. Empire lists a
type only when the country's tech reaches it, and a country can own a unit
above that (captured, bought, or built by the deity); such a unit keeps its
`type` number with nil for each type field, and the Nation pane calls it
"unknown type N". Sanctuary → 409.

**deity table reads** — *Serves: G-1, G-2.* `/nations`, `/relations`, `/world`
refuse a non-deity session (403) and decode with `Xdump::Decoder`, which
removes `passwd` from every record.

### 4.2 Rails ↔ gateway

**receive output** — *Serves: G-4, G-7.* `Internal::EmpireOutputsController#create`.
```
require the shared secret
if batch carries journal: record command
broadcast output
```

**broadcast output** — *Serves: G-4.* `EmpireOutputBroadcast.deliver`.
```
refuse kinds outside KINDS
refused → replace the command status line (COMMAND_STATUS) and stop: nothing saved, nothing in the transcript
append to scrollback, noting the positions it was saved between; observe sanctuary break
if answer or any prompt: remove the open-question line
if prompt: replace the prompt element
if command prompt: replace the BTU count beside Send (kept as it is while a question is open)
append the payload to the transcript, marked with those positions (flash and inform marked as alerts unless the player paused alerts)
if argument prompt: append the open-question line (not saved to scrollback)
```
The prompt goes before the output because new output makes the play page reload
its panes, and a page that already knows a question is open holds those reads
(`R-134`).

**missed output** — *Serves: G-4.* (`R-138`, `R-139`). Action Cable doesn't resend what
was broadcast while a page's websocket was dead, so the page fetches it
(`transcript_controller.js`, `TranscriptsController`).
```
the page keeps the position its transcript has reached, starting from the one it was rendered at
an output that starts there → show it, move the position to its end
the stream connects (the first time too), or an output starts past the position →
  GET play/transcript?after=<position>: the saved text after it, the prompt, and the panes
  put the text before any output that arrived after the gap; remove output the fetch already covers
  if nothing newer has arrived: put back the prompt, the BTU count and the open question, if they changed
the prompt comes from the gateway's list of open sessions: none open, or one busy → leave the page's own
fetched lines look as they do after a reload: no highlighting, no alert marks
the panes are what only a broadcast updates: game clock, warnings, budget, checklist, unread count,
  and the command help's standing; rendered from stored rows, no Empire call (D-28, D-58)
  replace each that differs from the page's, unless a broadcast replaced it during the fetch
```

**pane read slots** — *Serves: G-4.* (`R-122`). One Puma process serves every
game's pages and the gateway's output posts, and a pane read (map, nation, news
and relations, away headlines, route preview, distribution routes) holds a web thread while the
gateway runs commands, up to `EmpireGateway::VIEW_READ_TIMEOUT`. The gateway
drops an output post that waits too long, so pane reads may hold only
`GatewayReadSlots::SLOTS` threads at once, leaving `RESERVED_THREADS` for
output posts, play input and ordinary pages.
```
before a pane read, after the country and session are found: take a slot, or fail at once
  (EmpireGateway::Busy, handled as any gateway refusal: a pane refresh answers 204 and keeps
  what it shows, a route preview offers no path, the away headlines come back empty)
give the slot back when the read ends, however it ends
play input (PlaysController) and the internal endpoints take no slot
```

**record command** — *Serves: G-7.* `CommandJournal.record`: find or create by
`(game, country, sequence)`; stamp `turn` from `games.turn`; a lost
uniqueness race re-finds the winner's row.

**observe sanctuary break** — *Serves: G-5.* A batch line ending
`is no longer a sanctuary.` stamps `broke_sanctuary_at` once.

**sweep scrollback** — *Serves: G-7.* For rows whose `recent` exceeds
`Scrollback::SWEEP_THRESHOLD`: lock, move `recent` onto the gzipped
`archive`, empty `recent`.

### 4.3 Play input

**play input** — *Serves: G-3, G-6.* `PlaysController#create`.
```
session = open session for (game, current user's country)
the game is closed (**hours of play**) → the command status line says until when; send nothing
empty line and not at a question → do nothing
at a command prompt: apply the command's rate limit, per country (**rate-limit free commands**)
name moderation refuses → the command status line says so; send nothing
respell any country name typed in the wrong case (**country name case**)
echo the line (or show it on the question's line when answering)
send line, with the prompt it was checked against (a command prompt, or the open question)
```

**country name case** — *Serves: G-5.* (`R-126`) `EmpireCommands::CountryNameCase`.
Empire matches a country argument case-sensitively, by the exact name or the
start of only one name (`cnumb.c`), so Rails respells one typed in the wrong
case from the game's country names before the line is sent and echoed.
```
at a command prompt: resolve the command as the help pane does (PrefixResolver)
  each word in a country argument of its form (NAT, NATS, COUNTRY, CNUM/CNAME, with or
  without a role, or a choice offering one; a choice's own lower-case words excepted):
    starts with a letter, Empire wouldn't take it as typed, and ignoring case it is
    exactly one country's name, else the start of exactly one name
      → that name, in double quotes if it has a space; the rest of the line as typed
answering a question that asks for a country (CountryNameCase::COUNTRY_QUESTIONS)
  → the whole answer by the same test, with no quotes (Empire reads an answer whole)
anything else, or two countries matching → the line as typed; Empire decides
```

**rate-limit free commands** — *Serves: G-6.* `EmpireCommandLimit::ALL`
names each command and a tier, and takes each command's shortest unambiguous
abbreviation from `PrefixResolver.minimum_abbreviation` (D-53). Tiers:
strict (`announce`, `name`), relaxed (`telegram`, `flash`,
`wall`, `declare`, `xdump`), or listing (the free commands that draw a map or
print a line per sector or unit, such as `map`, `census`, `ship` and `dump`,
and `newspaper`). Strict and relaxed count each command on its own; listing
counts all its commands as one (`EmpireCommandLimit#allowance`), so switching
between them buys nothing. Applied only at a command prompt.

**moderate name** — *Serves: G-6.* `name <SHIP> <NAME>` is refused if any word
of `<NAME>` begins with a word on either moderation list
(`Masking.listed_prefix?`), and so is the whole answer to the `Name?` question
`name` asks when the line has no name (`running_command` resolves to `name`).
`~` (clear) is allowed.

### 4.4 Games

**create game** — *Serves: G-8.* `GameOrchestrator#call` in the request,
then `GameProvisioner#call` in `GameProvisionJob`.
```
options = GameOptions.new(...)               # validates or raises; a starts_at within PAST_START_LIMIT ago becomes blank, earlier is refused
  # an odd world_x or world_y is refused on either form: Empire's econfig-spec.h says both must be even
refuse if a game with that name exists
Game.create!(options.game_attributes, created_by)   # status pending; created_by is the admin or player; a name taken meanwhile is refused the same way
queue GameProvisionJob(game, options.to_h)   # the request returns here

# GameProvisionJob, every step safe to repeat:
write econfig, ship_types and schedule to the config volume, and their copies (GameConfig.write)
unless the data volume has newcap_script:   # fairland writes it last
  run `files -f`, then `fairland` with options.fairland_args, each in a short-lived container of the game image
    # per country: one home island of sectors_per_country - islands_per_country * island_size sectors,
    # and islands_per_country small islands averaging island_size, fewer where the world is crowded;
    # floor(size * mountain_percent / 100) of each island's sectors are mountains, its highest ones
unless a container with the game's name exists:
  ContainerManager#create(game id, env from options)   # the service adds label, volumes, limits, network or port
game.container_name = container name; empire_host, empire_port = ContainerManager.endpoint_for(id); start it
unless "Listening on" is in the container log: run again after READY_WAIT (at most READY_ATTEMPTS times)
unless the capital plan is stored:
  parse the newcap_script read above; refuse unless it has num_countries capitals
  store them as planned_capitals
enqueue set up game
```
The admin form reads `starts_at` and `ends_at` as local time in the browser's
IANA zone, which a Stimulus controller writes into a hidden `time_zone` field.
The controller turns each into a UTC instant with that zone, so the offset in
force on the chosen date applies. A time with a missing or unknown zone is
refused, never read as UTC (`R-107`). [D] Each time field's label names the
browser's zone. [D] An empty end field is filled with the current local time
rounded up to the next 10 minutes when it gains focus, so the native picker
opens there; a field left alone stays blank, and a fill the admin did not
change is cleared when focus leaves (`R-108`). [D] The start field loads
holding the local time `GameOptions::DEFAULT_START_AHEAD` from now, rounded
up to the next `DEFAULT_START_ROUNDING`, on the admin's form and the
player's; a re-rendered form keeps the submitted value. Below it, text says
how far off the chosen time is ("95 minutes from now", "39 hours from now",
"5 minutes ago"), in minutes up to two hours, hours under 72 and days after
that, each rounded down, and is rewritten just after each minute begins
(`R-150`). [D] On the admin's form a blank `starts_at` means
start now: the game goes running as soon as setup finishes. [D] So does a
`starts_at` no more than `GameOptions::PAST_START_LIMIT` in the past, which
`GameOptions` turns into a blank one; an earlier one is refused, and the
admin amends it. The form says both (D-62). `GameProvisionJob` rebuilds the
options with `GameOptions.restore`, which takes the stored start as it is,
since by then it may have passed.

The admin pages show times as the **times on pages** rule says.

A container that never becomes ready leaves a failed job at `/admin/jobs`
and the game pending, not set up, with its container in place. Works the
same in production and development (`R-74`).

**check a game's name** — *Serves: G-6, G-8.* (D-85, `R-154`)
`GameNameChecksController#show` → `Game.name_problem`. On both new-game forms,
once typing pauses, the page asks for the first reason a new game couldn't
take the name and shows it under the field, or says the name is available. A
name with a problem is invalid, so the browser won't submit it. **Create game**
checks the same rules again. At most 60 checks a minute per user.

**choose land** — *Serves: G-8.* (D-86, D-95, `R-152`, `R-153`, `R-178`) On both new-game forms the
number of countries, the width, the height, the sectors per country, the
percentage of mountains, how jagged coasts are, and the number and size of small
islands each have a slider beside the number box that is submitted. Changing the countries, by either, sets the
world to the recommended size; width and height can then be changed freely
until the countries change again. Changing the land leaves the size alone.
The form loads with `GameOptions::DEFAULTS`, whose world is the size
recommended for its countries. A box below says what the countries, size and land
mean together, and is rewritten as any of them changes
(`world_land_controller.js`):
```
largest = WorldLand#largest_per_country
        = floor((SPACING * shape * sqrt(world_x * world_y / 2 / num_countries) - SHORE) ** 2), 0 if the root is negative
          shape = 1, or 1 - TALL_LOSS * (world_y / world_x - 1) when world_y > world_x
          - islands_per_country * (ISLAND_ROOM - island_size) when island_size < ISLAND_ROOM
home island = sectors - islands_per_country * island_size
home island < GameOptions::MIN_HOME_ISLAND → "Too little land", invalid on both forms
sectors > largest → "Too much land for this world: it has room for at most <largest> sectors per country."
otherwise → the share of the world that is land
          + the home island's sectors and mountains, and the small islands
          + how roomy that is, by the home island's sectors that aren't mountains:
              cramped under 20, small under 26, room for a full economy, large from 70
          + (the sea below is narrower for a jagged coast, by about a sector at 50% on a 40-sector island)
          + with two or more countries, the sea between neighboring home islands, estimated:
              up to 2.5 sectors: can be bridged, in fortress range from the start; up to 5: too wide to bridge,
              in fortress range with enough technology; beyond: neither; wide ocean from 12
          + the recommended size, when it isn't the one chosen

recommended size = the world leaving RECOMMENDED_SEA (6) sectors of sea between neighbors at the
                   sectors per country chosen, rounded up to even sides, twice as wide as high;
                   once the width reaches the slider's end, only the height grows, to the same end
```
The sliders cover `PlayerGameCreation::BOUNDS` for a player, except that the
sectors slider stops at 200, where its box goes on. The admin's go to 99
countries, 256 a side and 200 sectors, and to a player's range for the rest; the
admin's boxes for size, sectors, mountains, coasts and small islands take more.
The browser and `WorldLand` make the same calculation from the same constants.
On the player's form too much land, and a world with one side more than
`MAX_SIDE_RATIO` times the other, are invalid and won't submit; the admin is
only told.

**player creates a game** — *Serves: G-8.* (D-85) `GamesController#create`
→ `PlayerGameCreation#call`, from `/games/new`, which uses the admin's form
fields (`shared/_game_options_fields`), with `min`/`max` from
`PlayerGameCreation::BOUNDS` and the ending rules in plain words. The start
field is required there, and a time sooner than `EARLIEST_START` or later
than `LATEST_START` is marked invalid in the browser, which won't submit the
form, with the reason under the field (`R-150`). A blank start, or one in the
last hour that `GameOptions` stores blank, means no start time to a player,
so it is refused.
```
options = GameOptions.new(...)                     # same reading and checks as create game
refuse unless each number is within PlayerGameCreation::BOUNDS          # R-141
refuse if one side is more than MAX_SIDE_RATIO times the other
refuse if sectors_per_country > WorldLand#largest_per_country           # fairland would fail (D-86)
refuse a blank starts_at, or one sooner than EARLIEST_START - START_CLOCK_SLACK from now   # R-141
refuse a starts_at more than LATEST_START from now
in one transaction, holding pg_advisory_xact_lock(LOCK_KEY):
  refuse if the user's pending or running games >= user.max_pending_or_running_games   # R-142
  refuse if all pending or running games >= Game::MAX_PENDING_OR_RUNNING_GAMES         # R-143
  refuse if the user created >= Game::PLAYER_CREATIONS_PER_DAY games in 24 hours       # R-144
  create game(options, created_by: user)
```
A pending game counts toward both caps, because its container is built as
soon as it is created; stopped and finished games don't. The lock lasts only
for the transaction, so it is safe through Neon's pooler. The creator gets no
admin power over the game (`R-147`). An admin's own create goes straight to
**create game**, records the admin as creator, and skips all of this
(`R-148`).

**hours of play** — **[D]** *Serves: G-1, G-8.* (D-91, `R-166` to `R-169`).
`PlayHours`: a game may be open only part of each day, from one whole hour
UTC up to, not including, another. The same hour for both means around the
clock, the default.
```
updates: at closing time and every update_minutes back from it, as far as opening time, never at opening time
  # open 9:00 to 13:00, every 60 minutes → 10:00, 11:00, 12:00, 13:00
refuse a new game whose update_minutes is longer than it is open each day
refuse a starts_at while the game would be closed
while closed:
  play input, answers to questions, route previews and the free rename are refused
  the play page still opens, and its pane reads still run on the player's session
  messages, the forum, joining and reserving are unaffected
```
The hours are fixed in UTC, so they don't follow daylight saving time. Pages
show them in the viewer's zone (`play_hours_tag`). A question still open at
closing time is ended by that time's update, which aborts running commands
(`src/server/update.c`).

On both new-game forms the hours are one bar with two handles
(`hours_slider_controller.js`), on one line with the minutes per update and
Blitz. The bar covers 48 hours, noon to noon to noon in the browser's zone,
and starts at midnight to midnight. The handles stay at least an hour apart,
and pulling one more than 24 hours from the other brings the other along.
Every position is the top of an hour UTC, so in a zone half an hour off UTC
the bar runs from 12:30 PM. An interval longer than the hours, or a start
outside them, is marked invalid on its field, so the browser won't submit it.

On the play page `play_hours_controller.js` disables the Send button and says
when the game opens (`next_opening_tag`), and changes an open page over at closing and opening
time. The field stays usable, so a line can be written ahead.

**render schedule** — *Serves: G-8.* (`R-20`, `R-166`, D-67). `ScheduleRenderer#render`:
`[starts_at | anchor]` then `every <update_minutes> minutes [until <ends_at>]`.
A game with **hours of play** gets two lines for each of the day's updates
instead: its first time after `starts_at` or the anchor, and
`every 24 hours [until <ends_at>]`.
A repeating line repeats after the last single update, so nothing runs before
`starts_at`. A game with no `starts_at` gets its creation minute as that first
line (`GameProvisioner` passes `game.created_at` as the anchor); it is already
past when Empire reads it, so it runs no update, but Empire counts the repeats
from it rather than from whenever the server last started.

**updates after downtime** — *Serves: G-3, G-8.* (`R-20`, D-67). Empire's own
behavior, not the app's: when a game's server starts again after being down
(a crash Docker restarts, or **admin stop / start**), it runs none of the
updates it missed. It reads the schedule, keeps only times at least 30 seconds
ahead (`update_get_schedule` in `src/server/update.c`), and runs the next one
on time. An update it wakes for more than a minute late is skipped with
"Missed the update!". Every update advances the same number of ETUs however
long the gap (`info/Time.t`), so downtime pauses the world rather than
squeezing time into it. Because the schedule counts from a fixed line, the
times stay where they were across a restart. **refresh status** reads the turn
and next update again, so the clock pane follows.

**set up game** — *Serves: G-1, G-8.* `GameSetup#call`, in `GameSetupJob`.
```
refuse if set_up_at
open a deity session with deity_login_password
unless deity_password: store a new one, then edit c 0 r <it>
for each capital in the capital plan not already created:
  create Country(number, placeholder name, capital) → add <n> <name> <pw> p → newcap <n> <x>,<y>
  a question at any step → Interrupted
log in as each country with its stored password → fail loudly if refused
set_up_at = now
if starts_at in the future: schedule start game at starts_at, remind at starts_at − offset
else: status = running
```
No repair: a failed setup is recovered by destroying the world and running it again.

**reserve / cancel** — *Serves: G-8.* `ReservationsController`. Only a pending
game; refused when `seats_taken ≥ seat_cap` (`seat_cap` = countries created).
Cancelling stamps `cancelled_at`.

**say we'll email** — *Serves: G-7, G-8.* (`R-175`). The pages where a player
gets a country say which mails follow: the games list, while a pending or
running game is on it; a pending game's page, with the reservation form or
the player's reservation; and a running game's page, with the join form,
where only the end is still to come. The new-game form says it too, and that
its creator gets a country only by reserving one, since **start game** and
**mail the finish** go to players, not to the creator.

**remind** — *Serves: G-8.* `GameReminderJob`: before `starts_at`, mail each
active reservation with no `reminded_at`, then stamp it.

**start game** — *Serves: G-8.* `GameStartJob`, at `starts_at`.
```
return unless pending and starts_at past
for each active reservation: claim country(user, reservation.country_name); a failure is logged and skipped
status = running
for each active reservation: mail game_started   # their country and the play link, or how to join (R-151)
```
The status changes before the mail, so a retry returns at the first line
and mails no one twice. A game whose start comes sooner after setup than its
`reminder_offset_minutes` sends no reminder, only this mail.

An open games list counts down to `starts_at`, then says "Starting…" and
refreshes itself every 10 seconds, at most 3 times, until this job has run
(`countdown_controller.js`, `R-170`).

**claim country** — *Serves: G-3, G-8.* `CountryClaim#call`.
```
refuse unless set_up; refuse if the user already has a country here
in a transaction:
  country = lowest-numbered unclaimed, FOR UPDATE SKIP LOCKED   # two claimers get two countries
  validate the name locally   # a listed word is refused here, and when reserving or renaming (R-24)
  deity: edit c <n> n <name>; Empire's reason (text before its Usage line) → NameRejected
  log in under the new name
  write user, name, claimed_at
```
**start game** and **join until sanctuary ends** call it. A signed-in
player with no country in a game is sent to the game's page, which offers the
reservation form while it is pending and the join form while it is running.

**join until sanctuary ends** — **[D]** *Serves: G-5, G-8.* (`R-114`, D-64).
A player can join a game until some country in it has left sanctuary: before
the start by reserving, after it by taking a free country at once. A game
started at once has no reservations, so this is how it gets players.
`JoinsController`, from a form on the games list and the game page
(`games/_join_form`), rate limited per player.
```
a signed-in player with no country in the game:
  pending → reserve, as **reserve / cancel** says
  running → Game#join_refusal:
    not set up                                   → "isn't running"
    any country with broke_sanctuary_at          → "closed to new players: a country has left sanctuary"
    no unclaimed country                         → "is full"
    otherwise → claim country(user, the name typed) at once, then open the play page
  a refusal, or a claim that fails (name rejected, gateway or deity lock busy) → the games list, saying why
```

**free rename** — *Serves: G-5.* `CountryRename`, behind Flipper
`:f202608_country_rename`. Once per country (`renamed_at`), the same
server-first steps as claiming.

**refresh status** — *Serves: G-4.* `GameStatusRefreshJob`, every minute
(in development too): for each running, set-up game whose `next_update_at` has
come, or whose `turn` or `next_update_at` is unknown, read `xdump game` (turn)
and `xdump updates` (next update) on a deity session and write them to the row.
An hourly run (`all: true`) reads every running game, so an update forced or a
schedule changed outside the app shows within the hour (`R-137`).
When the turn has advanced, also write `last_update_at`: the `next_update_at`
it replaces, or now if that was unknown, and queue a `StarvationReadJob` for
each claimed country (**warnings pane**). A changed reading replaces the
**game clock** on every country's stream.

**evaluate ending** — *Serves: G-7.* `GameEnder#call`.
```
return unless running
scheduled:     ends_at passed → finish game
last_standing: return if turn unknown or turn == ending_checked_turn
               read the world; on success ending_checked_turn = turn
               the game has more than one country row, and at most one country holds any sector → finish game
admin_declared: nothing here
not finished by its rule → end when idle
```
`GameEvaluationJob` runs it every minute for each running game, so it keeps
up with any update interval while reading each world once per turn (`R-72`).
Both rules read the decoded world tables through the
gateway's `/world` read. The standings they record are **final standings**.
`scheduled` finishes on time even when the world can't be read, taking its
standings from the latest saved snapshot, and with none only when there is
no snapshot either. `last_standing` decides only from a live read.

**end when idle** — *Serves: G-7, G-8.* (D-90, `R-163`, `R-164`) Part of
`GameEnder#call`, for every running game whatever its ending rule.
```
idle_since = the later of the start and the latest journaled command, any country's
return if idle_since is less than IDLE_WARNING_AFTER ago
not warned since idle_since:
  return if the scheduled end comes before the notice would run out
  idle_warned_at = now; mail idle_warning to the creator
warned, and IDLE_END_AFTER - IDLE_WARNING_AFTER has passed since:
  finish game("Nobody gave a command for 10 days.", final standings)
  mail idled_out to the creator, unless they hold a country and so get **mail the finish**
```
A command starts it over. A game with no creator recorded is ended the same
way, with nobody mailed. Pending and stopped games aren't checked; one started
again after a long stop gets its full notice before it ends.

**final standings** — *Serves: G-7.* `FinalStandings.from_tables(tables)`,
from a live `/world` read, or from `WorldSnapshot.reconstruct` at the latest
captured turn when that read fails (D-82):
```
for each nat row whose stat is not unused or deity:
  number, name, sectors (sect rows owned), civilians (sum of sect civil),
  military (sum of milit over sect, ship and land),
  money, tech, research, education, happiness (from nat; floats to 2 places),
  ships, planes, land_units, nukes (rows owned in each table)
sort by sectors, most first, then by number     # the ranking the finished page uses (D-33)
```

**finish game** — *Serves: G-7.* `Game#finish!(reason:, standings:, by:)`:
refuse if already finished; write `status = finished`, `finished_at`,
`ending_reason`, `standings` and `finished_by` together, then queue
`GameContainerStopJob`, which stops the container and is retried while Docker
refuses (D-30). The volumes stay. It also queues **mail the finish** for each
country a player claimed, and, if the game was still pending, **mail a called-off
game** for each active reservation whose player has no country in it.

**mail the finish** — *Serves: G-7.* `GameMailer#game_finished`, one per
claimed country, queued after the finish commits (D-82):
```
to: the country's player; subject "<game> has ended"
the reason and the final turn
"Your country, <name>, finished <Nth>"          # its place in the standings
every country in the standings: rank, name, player display name (D-69), each final-standings stat
no standings → "The final stats could not be read."
a link to the finished game's page; never an email address
```

**mail a called-off game** — *Serves: G-8.* (D-85, `R-155`)
`GameMailer#game_called_off`, one per active reservation, when a pending game
finishes:
```
to: the player who reserved; subject "<game> won't be played"
that it was ended before it started, the reason, and the country they had reserved
a link to the games list; never an email address
```

**admin declares finished** — *Serves: G-7, G-8.* `Admin::GamesController#finish`
→ `GameEnder#declare`, from the admin game page, for a running game under any
ending rule.
```
refuse a blank reason
GameEnder#declare: refuse unless pending or running   # the admin page offers it for running games only
finish game(reason, running ? final standings : nil, by: the admin)   # same read and snapshot fallback as the evaluator
```

**creator ends a game** — *Serves: G-8.* (D-85) `GameEndingsController#create`
→ `GameEnder#declare`, from the game's page, which shows the form to the
creator of a pending or running game.
```
game = the creator's own game by name, else 404             # an admin who isn't the creator gets 404 too
reason = the reason given, or "Ended by the player who created it."
refuse a reason either moderation list masks              # it is shown publicly and mailed to every player
GameEnder#declare(reason, by: the creator)                  # a pending game finishes with no standings; anything else is refused
```
A pending game may still be provisioning or being set up when it is ended.
`GameProvisioner` reads the row before it starts and again once the container
is recorded, `GameSetupJob` before setup, and `GameSetup` before it marks the
game set up; each stops there on a finished game, queues
`GameContainerStopJob` if a container exists, and never sets the game running.
`GameReminderJob` mails no reminder for a game that isn't pending (`R-149`).


**reconcile containers** — *Serves: G-8.* `GameReconciler#call` compares
labeled containers with `games` and reports three kinds of drift: a container
with no row, a row with no container, a status that doesn't match. Reports
only, never fixes. Only games with a `container_name` are compared; a game
whose container hasn't been created yet has nothing to compare with. `GameReconciliationJob` runs it on the
production schedule and sends any drift to the logs and Sentry (`R-33`). The
job also writes each listed container's image to its game's `server_image`
when they differ (`R-161`), and copies the config files of a game with no
`econfig` stored from its volume, keeping any copy already there (`R-162`).

**edit schedule** — *Serves: G-8.* Write the game's schedule file to its
config volume and store its copy (`GameConfig.write`), set
`update_minutes` from its first `every N minutes` / `every N hours` line, or
the shortest gap between its daily times when it is written as **hours of
play** are (nil if nothing repeats), then `reload` on a deity session, show `xdump updates`, and,
for a running game, do **refresh status**'s reading and writing on that same
session, so every play page's game clock shows the new next update at once.
If that fails, `next_update_at` is cleared, so the next **refresh status** run
reads it.
A game with no container yet has no schedule to edit.

**admin stop / start / destroy** — *Serves: G-8.* Stop and start the
container (`R-73`, D-32):

```
stop:  docker stop; if pending or running: status_before_stop = status, status = stopped
start: docker start; if stopped: status = status_before_stop, status_before_stop = nil
       if pending, set up and starts_at passed: queue GameStartJob
```

The last line is there because `GameStartJob` skips a game that isn't
pending, so a start time that passed while the game was stopped needs another
run. Jobs that act on running games skip a stopped one. Destroy (D-55) needs the game's name typed to confirm; it deletes
the row and everything recorded about the game (every association on `Game`:
countries, reservations, capital plan, messages, commands, snapshots, slices,
serious matches, container restarts), keeps the game's reports with no game, then queues `GameContainerRemovalJob` to remove the container and
its `-config`, `-data` and `-backup` volumes (`remove_volumes` refuses any name but
`playempire-game-<id>`), and `GameBackupRemovalJob` to delete its archives from
R2 `GameBackupRemovalJob::WAIT` later, after any upload under way; it refuses a
game that still has a row (`R-165`). Cloudflare can keep serving the game's animations from its cache for up
to a year, and the page says to purge `assets.playempire.net` by hand if they matter. A job queued for the destroyed game
(start, reminder) is dropped when it runs.

**one deity-session user at a time** — *Serves: G-8.* (`R-71`, D-9). Every
caller that opens a game's deity session (setup, status refresh, snapshot
capture, relations read, ending evaluation, renames, admin pages) goes
through `DeitySession.open`:
```
take the lock: UPDATE games SET deity_locked_until = now + hold, deity_lock_token = t
               WHERE id = game AND (deity_locked_until IS NULL OR deity_locked_until < now)
  no row updated → poll until `wait` runs out, then raise DeitySession::Busy
open the deity session, run the caller's block
ensure: close the session; UPDATE games SET both to NULL WHERE id = game AND deity_lock_token = t
```
`hold` is `DeitySession::HOLD` (setup asks for longer); `wait` is
`DeitySession::WAIT` for jobs and `DeitySession::PAGE_WAIT` for pages.
`Busy` is an `EmpireGateway::Error`, so each caller handles it as it handles
an unreachable gateway.

### 4.5 History

**capture snapshot** — *Serves: G-7.* `WorldSnapshotCaptureJob`, every
minute in production.
```
for each running game with a turn:
  skip if a snapshot exists for game.turn     # an update holds the lock every command needs
  tables = gateway /world on a deity session      # passwd already removed
  kind = full if first, or FULL_INTERVAL − 1 snapshots since the last full; else delta
  delta = changed or removed records against the reconstructed previous turn
```

**reconstruct** — *Serves: G-7.* `WorldSnapshot.reconstruct(turn)`: the
nearest full at or before `turn`, then each delta after it in turn order;
nil if there's no full.

**read world at a time** — *Serves: G-7.* `WorldReader.state_at` /
`.at_turn`: the reconstructed world at the last snapshot at or before the
time, plus the commands issued since. No reconstruction between turns.

**see history** — *Serves: G-2, G-7.* `Game#history_visible_to?(viewer)` =
finished, or viewer is an admin. Snapshots, timeline and movie all call it.
Refusal is a 404. Forum embeds and slices are stricter: they show finished games
only, to admins too.

**picture the world** — *Serves: G-7.* (`R-176`, D-94) `WorldPicture`: what a
map of a captured world shows, from the deity's snapshot, whether or not any
player reached it. The finished game's page, the replay, the sector embed and
the slice all draw from it.
```
every sector, as a hex: its type's map character;
  a country's land in its color; brightness = half its efficiency, half what is in it
    (each of HOLDINGS adds up to its points, by the square root of its share of plenty; 100 at most)
  land nobody owns in a neutral gray, brighter the richer the ground (GROUND: iron, gold, fertility, oil, uranium)
  sea brighter the shallower it is
  brightness goes in steps of LEVEL_STEP, so small changes aren't redrawn in a replay
one marker per sector for each of ships, planes and land units, in the owner's color
each country's name, while it still holds its capital: in the sea as near the capital as it fits (NameSpots),
  else over as little land as possible; nearer its own landmass than another large one; under the units' markers;
  in a window, off the center sector, which is what the window is there to show, unless there is no other room
  a name's spot depends on coastline, capital, name and window only, so it stays put through a replay
countries take WorldPicture::COLORS colors in order of number, then the same again
a window (embed, slice) = the sectors within `size` rows and twice as many steps of x of a center, wrapping at the world's edges
```

**replay** — *Serves: G-7.* (`R-177`, D-94) `WorldMovie` turns a game's
snapshots into one JSON document: the first turn whole, then only what changed
at each later one, with at most `MOST_HEADLINES` headlines a turn. A finished
game's is cached for good.
```
the map opens on a turn: the last one on the game's page, ?turn= on the timeline
Play, or the slider → fetch the movie once, then draw every turn in the browser,
  each country called by the name it ended with
playing: a turn where nothing changed passes quicker; newly claimed land flashes green, land that changed hands red
headlines, most important first: a country's last sector lost, a capital taken, sanctuary broken,
  land taken, lost or claimed, the first ship, plane, land unit and nuclear weapon
at rest on a turn, on the timeline: load that turn's commands (Turbo frame `timeline-commands`)
a turn that wasn't captured → the last captured one before it
```

### 4.6 Communication

**send message** — *Serves: G-6.* `MessageDealer.deliver`.
```
audience = direct: the named countries | announce: every country | wall: sender's allies read live (relations, deity session)
drop recipients whose player is blocked either way with the sender's
none left → nil (nothing stored)
one transaction: Message (addressed_to = direct: every named country's name | otherwise empty)
                 + one MessageDelivery per recipient
```
A failed relations read gives a wall no recipients.

**notify arrival** — *Serves: G-4.* `MessageBroadcast.deliver`: for each
recipient except the sender, a fresh unread count and, unless they paused
alerts, a hidden-tab alert (`EmpireOutputBroadcast.alert`, into
`#tab-alert-feed`, never the transcript).

**sent list** — *Serves: G-6.* (`R-131`). The Messages pane lists the
player's own messages under Sent, newest first. Each shows its kind, its time,
its body (masked like the inbox) and who it was addressed to: the
`addressed_to` names for a direct message, "every country" or "your allies"
for the other kinds. It never lists deliveries, so a recipient dropped by a
block stays hidden from the sender (D-41).

**block / unblock** — *Serves: G-6.* One row per pair; either direction counts;
can't block yourself.

**report** — *Serves: G-6.* Copy body, author name and game into a `Report`.
Nothing is deleted or hidden because of a report.

**mask** — *Serves: G-6.* `Masking.mask(text, mask_words:)` at render, through
`mask_for_reader`, which takes the reader's switch, or on for someone signed
out; see the moderation lists table.

**record serious match** — *Serves: G-6.* After a Message, Command, ForumThread
or ForumPost is created, one `SeriousMatch` per distinct serious word in its
body, its command line or its title.

**resolve moderation item** — *Serves: G-6.* An admin stamps `resolved_at` on
a report or serious match. Nothing is deleted.

**post to the forum** — *Serves: G-6, G-7.* Reading is open to anyone;
posting needs a session and a **display name**, and each author is shown by
that name, never by their account (`R-117`). Markdown through `commonmarker`, then `sanitize`;
a post's first game reference outside code is taken out before sanitizing and
its embed put back after; one inside a link, and any others, stay as text (`R-50`). A still
`sector` or a `unit` is cached once shown, after checking that the game exists and is finished:
```
key   = forum-embed, ForumEmbedsHelper::EMBED_VERSION, game id, the game's last captured turn, the turn shown,
        then sector, x, y, size   or   unit, type, uid
value = the embed's HTML, or nil if it can't be shown
```
A `command` is masked for each reader and an animation has its `Slice`, so neither is. A post has at
most `ForumPost::MAX_LENGTH` characters and a title
`ForumThread::MAX_TITLE_LENGTH` (`R-181`). Each player may start `Forum::ThreadsController::THREAD_LIMIT` threads
an hour and post `Forum::PostsController::POST_LIMIT` replies in 10 minutes;
past that the post is refused with a note. Rack-attack's `forum/ip` throttle
limits all forum writes from one address, across accounts (D-54).

**render slice** — *Serves: G-7.* `Slice.for` finds or creates the row for
the key; `SliceRenderJob` renders once from snapshots and attaches the GIF,
each frame the **picture the world** window around the center. A turn with no
snapshot draws a blank sea frame. The job has a queue and a worker thread of its
own, so animations can't hold up the jobs games depend on (`R-180`).
```
the range ends after Slice::MAX_TURNS turns or at the game's last captured turn, however far the reference asks
a window up to USUAL_SIZE makes an image of the same width, the smaller the window the larger its hexes;
  a larger window makes a larger image
a game with Slice::MOST_PER_GAME slices gets no new ones; a reference that needs one stays as text
one job per slice waits or runs at a time; another asked for meanwhile is thrown away
each snapshot in the range is read once
under each frame's map: "GAME · turn N · around (X, Y)", N padded so nothing else moves; a long name is cut short
the file is stored before it is attached, so a failed upload leaves the slice not drawn, to be tried when next seen
Slice.drawn? = its file is in Slice::FOLDER; one drawn in an older look is drawn again when next seen
the image is linked at active_storage.asset_host, cacheable for a year
```

### 4.7 Backups

**archive** — *Serves: G-8.* `empire-backup`, a static program in the game
image (`empserver-docker`'s `docker/empire-backup.c`), named by econfig's
`pre_update_hook` and run by the server before every update through
`system()`. The image's `/bin/sh` is the same program, and accepts only the
command that runs the backup. A gzipped tar of the data directory into `/backup`,
leaving out Empire's `server.log` (its lines also reach stderr); keep the
newest `GameOptions::BACKUP_KEEP` (passed in as `EMPIRE_BACKUP_KEEP`); cut `server.log` to its last 1 MB once it passes
4 MB; print `empire-backup ok` or `empire-backup failed`, and **always exit
0** (a non-zero exit makes Empire skip the update).

**upload to R2** — *Serves: G-8.* `BackupUploadJob`, every 10 minutes: for
each running game with a `container_name`, read the newest archive from that
container's `-backup` volume through the game-containers service, which reads it with a short-lived container, upload to
`backups/<game.id>/<archive>` in the private bucket `BACKUP_BUCKET` (`R-179`)
unless present, stamp `backup_uploaded_at`,
prune to the same count.
The game-containers service unreachable, a running game with no container,
and an empty volume are each logged with the reason. An archive that can't be
read and an upload R2 refuses are also reported to Sentry, since either means
no copy of the game is leaving the VM.

**check freshness** — *Serves: G-8.* `BackupFreshnessJob`, every 10 minutes,
for the same games as **upload to R2**: take the later of `last_update_at` (the update that ran) and a past
`next_update_at` (one that never ran) among those more than
`BackupFreshnessJob::GRACE_PERIOD` old; read that container's log since just
before it; no `empire-backup` line, or a `failed` one → warn and report to
Sentry. The game-containers service or Docker unreachable, or a running game
with no container to read, is reported the same way, since neither lets the check run.

### 4.8 Help

**command help** — *Serves: G-5.* (`R-128`, `R-132`). Worked out in the browser
from the typed line alone (`command_line_help.js`), so typing sends nothing; the
server has the same logic (`EmpireCommands::CommandHelp`). Never touches Empire.
```
catalog = CommandHelp.catalog, built once per process (CommandHelpCatalog), rendered
  into the play page: every command visible in sanctuary or once active, in
  CommandTable order, with its form parsed into arguments, each glossed, the
  command's manual page, and ArgumentValidator's tables; an argument that takes
  one of ValueTypes' fixed sets of words names it (value_type), and the catalog
  carries each set with what its words mean
standing = sanctuary until broke_sanctuary_at; replaced on the page when the server
  confirms a break (SanctuaryBreakCapture → EmpireOutputBroadcast)
word = first token; resolve by prefix against the commands visible in that standing
info/help <topic> → the pane asks GET command_help for that manual page, once typing pauses
else → the command's arguments, the next one marked, each typed word checked by
       ArgumentValidator's rules (a word still being typed only as a prefix)
       a number may be negative only where the command gives that a meaning
         (ArgumentValidator::SIGNED_NUMBER_COMMANDS: enlist's quota, demobilize, load, tend, sell, ...)
words split as Empire's parse() splits them (EmpireCommands::LineWords): a double-quoted
  name with a space is one word, and an unclosed quote is a word still being typed
a country argument's gloss says a name with a space goes in double quotes
the map reads the same answer to know which argument is being typed
```
The browser copy and the Ruby one must agree on every line; R-132 runs both
over a long list of lines and compares them (D-53).

**context line** — **[D]** *Serves: G-5.* (`R-133`, D-81). One line above the
command field, in the prompt block while Empire isn't asking a question. Worked
out in the browser on every change to the field (`commandContext` in
`command_line_help.js`); nothing on the server shows it, so it has no Ruby copy.
```
nothing typed → blank
first word, no space after it yet:
  it names one command (command help's resolve) → that command's form
  else → the names of the visible commands it begins, in name order (none → blank)
after it, the argument command help marks current has a value type
  (EmpireCommands::ValueTypes: designate's designation; every <COMM> argument):
  the word being typed names one value, by Empire's matching rule → "<value> <meaning>"
  else → every value, in ASCII order
anything else (no value type, an invalid word, no command, info/help) → blank
the prompt block is replaced each time Empire prompts; the line refills from the field
```
A designation is one exact character (`sct_typematch`) and only those a player
may designate are listed; a commodity is its first character, case-sensitive
(`item_by_name`). A choice such as `<COMM|"land"|"plane">` has no value type,
since its words come from more than one set. The line is monospace and keeps
the case typed, because case matters to Empire.

**sanctuary hint** — *Serves: G-5.* (`R-111`). Empire hides every command
whose permission bits a country lacks, so a country in sanctuary gets the typo
reply (`"map" is not a legal command`) for every command that needs an active
country, until it types `break`. The app says so, from its own copy of the
permission table (**command help**'s catalog, from `PrefixResolver`), and never asks Empire (D-58).
```
a hint is given when:
  the page's standing is sanctuary
  and word resolves to no command (or several) among those visible in sanctuary
  and word resolves to exactly one command among those visible once active
help pane: no visible match and a hint → { error: "no match", hint: CommandHelp.sanctuary_message }
```
The transcript shows Empire's reply unchanged and adds nothing (D-61).
A command an active country can't see for lack of a capital (`CAP`) or money
(`MONEY`) gets no hint: the app has no record of either without a new Empire read.

**autocomplete** — *Serves: G-5.* Tab completes the first word against
the commands **command help**'s catalog shows visible in the page's standing;
deity and testing commands are never in it. In the command field Tab belongs to
completion (D-59): it never moves focus to the next control, even when there is
nothing to complete. Shift-Tab keeps the browser's meaning, so a keyboard
user can still leave the field.

**command field keeps the keyboard** — **[D]** *Serves: G-5.*
(`R-106`, D-59). On the play page, typing goes to the command field wherever
the player last clicked, so clicking the map, a pane or a button never means
clicking back into the field before typing.
```
a key pressed on the play page (command_controller.js):
  a modal dialog is open (dialog:modal; the inline Map and Nation panes are not modal),
    or another text field has focus → the key goes there
  Ctrl, Cmd or Alt held, or Shift with an arrow; or Tab, Enter or Space on a focused
      button, link, checkbox or radio → the browser's own meaning (copy, find, selection,
      keyboard navigation)
  a printable character ("/" included), Backspace, or an arrow → into the command field
    at its cursor: up / down step through **command history**; left / right move the cursor
  Tab with nothing focused → focus the command field
  anything else (Page Up/Down, Home, End, Escape) → its ordinary meaning
```

**translate question** — *Serves: G-5.* `PromptTranslator` matches the open
question exactly and returns its meaning and a hint; no match shows Empire's
text alone.

**map and command line** — *Serves: G-5.* Typed coordinates highlight cells;
direction letters typed as the command's path argument (the one its form
spells `<PATH|DESTINATION>`, matched by position) draw a route from the last
coordinate before them, or for `navigate` given ships rather than a sector,
from the flagship's sector (**sail route**); the same letters as any other
argument draw nothing (`empire_directions.js`, `Empire::Directions`); a click
puts a cell into the command as the **map cell click** rule says. For move,
test, explore and navigate the route is checked against the map and the first
step the server would refuse is marked (D-48).
Warnings only. A route wraps around the world's edge as Empire's does, from
the world's size the page is given (`Game#world_x`, `#world_y`); a step across
the edge is drawn as half a step leaving the map on one side and half a step
coming in on the other, and the arrowhead is on the route's last sector. The
Distribution layer's routes are drawn the same way.

**map cell click** — *Serves: G-5.* (`R-65`, `R-75`, `R-95`). What choosing a
sector on the map does, whether the player clicked its cell or a linked
coordinate that points at it. One path for both (`activateCell` in
`map_interaction_controller.js`). A click either fills the command or selects
the cell, never both. A grid position between two sectors (x + y odd, which no
sector has; `MapsHelper#map_sector?`) is spacing: it carries no coordinates,
so a click on it does nothing, it has no hover tooltip and it never highlights.
```
a question is open → select the cell; fill nothing
the line is "move|explore <item> <x,y> <amount>", plus at most a destination already typed
  → fill: the route from Empire's bestpath, else the bare coordinate, or nothing for an explore
          Empire can't route (**path from Empire**)
the line is "navigate <ships>", plus at most a path already typed, and the route's start is known
  → fill: the route worked out from the player's map, else the bare coordinate (**sail route**)
the argument being typed is a sector, or one of its alternatives is (its type from the help
    endpoint, read without a role before a dash or space: SECT, SECTS, SECTOR, DESTINATION,
    DEST, DISTSECT, so ap-SECT, from-sector, op sect and <DISTSECT|.|h> count)
  → fill: it replaces a word still being typed, or goes after the last space, after any
          sector already typed for an earlier argument
anything else → select the cell, which the **sector inspector** shows
a fill leaves the selection and the inspector as they were, and puts the cursor back in the field
```
The mouse pointer over the map says which a click will do
(`data-map-click` on the map, set by `showClickMode` from the same test the
click uses): a pointing hand when it will select a cell for the inspector,
for information; a crosshair when it will fill the command, an action.

**path from Empire** — **[D]** *Serves: G-5.* (`R-75`, D-46). A route for a
clicked destination comes from Empire's own `bestpath` on the player's session.
Neither Rails nor the browser computes a path, except a ship's, which the
browser works out on trial (**sail route**, D-78).
```
a **map cell click** while the line is "move|explore <item> <x,y> <amount>" (anything after the amount is replaced):
  explore, and the cell is one step from <x,y> → write "<letter>h" after the amount, owned or not; no request
  otherwise POST route_preview {from_x, from_y, to_x, to_y, explore?} → RoutePreviewsController (rate limited per country)
    each coordinate an integer within bounds, else 400 and no Empire call
    move: run "bestpath fx,fy tx,ty" on the player's own session (EmpireGateway.run_command)
      path = EmpireCommands::BestpathOutput.path(output)   # "<letters>h", or nil
      nil when: no owned path, a sector not owned (Empire prints nothing), a path cut short ("..."),
                a question open, a timeout, a refusal
      → {path}
    explore: run "bestpath fx,fy @tx,ty:1"   # the destination and its six neighbors; a line for each owned one
      path = BestpathOutput.explore_path(output, world size)
        the destination has a line → its own path (nil for no owned path)
        else the cheapest neighbor with a path, its "h" replaced by the step into the destination, then "h"
        else nil
      → {path, unreachable: path is nil and Empire answered (the gateway discarded nothing)}
  browser:
    path → write it after the amount; the route overlay draws it
    no path, move, or explore to a sector the map shows owned → write the clicked "x,y"
    no path, explore to a sector not owned → leave the line as typed
    unreachable → leave the line as typed; the status line says no owned path reaches the sector or one next to it
  typing while the request is out wins; the player sends the command (D-57)
```
`bestpath` costs no BTUs (D-58, R-105) and routes only between sectors the
player owns, so a `move` preview works only inside the player's own territory;
elsewhere the coordinate goes in and Empire routes when the command runs.
Empire routes a typed `explore` destination through owned sectors only too, so
a coordinate not owned would fail; an `explore`'s route is instead Empire's
path to an owned sector next to the destination plus the step into it, the
same route a player would type. The one-step `explore` needs no lookup, so the
browser writes it. `@x,y:1` wraps at the world's edge as Empire's sector
ranges do (`xydist_range` in src/lib/common/xy.c).

**sail route** — **[D]** *Serves: G-5.* (`R-130`, D-78). A trial: `navigate`'s
route is worked out in the browser from the player's own map (`sea_route.js`),
because Empire can't give a sea route without moving the ships. Everything that
computes routes is in that module and its one caller, so it can be taken out;
the arrow for typed letters doesn't depend on it.
```
where it starts (navigateOrigin): the sector typed as the ships ("navigate 2,0 yy"), else the
  flagship: the first selected ship, from the Nation pane's rows, that is the player's, has a
  crew, and isn't held in its sector (an owned sector of type land, a canal its type can't
  use, a harbor below 2% or a bridge span below 60%); ships selected by number, a list like
  1/2/3 in that order, or a fleet letter in number order (`shp_sel`, `shp_may_nav`)
  anything else (a condition, a ship not in the Nation pane) → no start: no arrow, and a
  click puts the coordinate in as before
typed letters: drawn from that start; a step is marked refused (`routeBlock`, D-48) into an
  owned sector of type land, a harbor below 2% or a bridge span below 60%, or into another
  country's sector the map shows as land (not sea, a harbor, a bridge span or "?"); never
  into a sector the map shows nothing in, and the check goes on past one; a canal is left to
  the server
a click on a destination: the fewest-steps route (seaRoute) through sectors a ship may enter
  by Empire's route finder (`cost_sail`): an owned one by its type's `nav` from `sect-chr`
  (sea; harbor at 2%+; bridge span at 60%+; never a canal or land), any other only if the
  player's map shows it as sea or shows nothing; over the whole world, wrapping around its
  edges; written after the ships as letters and "h", replacing anything
  typed there, else the clicked coordinate; no request, and the player sends the command
an ally's harbor, which Empire would route through, is never used: the map doesn't show
  alliances
a path that runs into land the map didn't show: Empire prints "can't go to x,y", drops the
  rest, and asks for a new path (**translate question**: "Your ships are at x,y, …")
```

**manual** — *Serves: G-5.* Pages generated from the `.t` sources plus
hand-written overlays; see-also lists and inline `info <topic>` become links;
subject pages are built from the see-also lists
(`ManualController::SUBJECTS`). Readable signed out. `info` and `help` are
intercepted in the gateway; the help pane shows the page. `apropos`, which
searches the server's own help files, is intercepted too, and its answer points
to the manual's search (D-84). On the play page the
Command help pane's Open shows the manual in a modal, at the page for the
command being typed (looked up first if the pane hasn't yet), or at the front
page when nothing is typed or the line is an answer; until that page arrives
the modal shows "Loading…", never the page read last. The modal keeps one
height whatever the page holds, so a short search result doesn't shrink it. The front page's search
field takes the keyboard when it opens there, and searches 300 ms after typing
stops.

The front page links Sector-types and Syntax on their own at the top
(`ManualController::FRONT_PAGES`; a search lists them in Concepts as usual),
then lists Introductions, Subjects, Concepts, Commands and Servers. An
Expert checkbox at the top right of the index and of each subject page, off at
first and kept in the browser (localStorage `pe-manual-expert`), shows the
pages marked Expert and the Server chapter; unticked, they are left out of
every chapter, and a chapter left empty is left out too. A search that matches
pages it is leaving out says how many ("1 Expert page matches.", or "N more"
beside pages shown) with a Show Expert pages button that ticks it; ticked, the
line is hidden. Pages take Empire's
level, except where `ManualController::LEVEL_OVERRIDES` sets one (Kill is
Expert: it is about the connection, not the game) (`R-119`).

Each page and subject page ends with a notice (`manual/_license`): who holds the
copyright in Empire's help text, that it was changed for this site and when, its
license, and a link to the credits page (`R-173`, D-2).

**credits page** — **[D]** *Serves: G-5.* (`R-172`, D-93). `CreditsController#show`:
what Empire is, its history and lead authors, the version the games run with
what was changed in it, and its license, now and before; and which parts of the
website are under that license, the rest being under none. Readable signed out.
The footer of the games list, the forum's front page and the account page
(`shared/_footer`) links to it, and so does the manual's front page. It uses
the manual's Turbo frame, so from the Command help modal it opens in the modal.

### 4.9 Site gates and admin pages

**launch gate** — *Serves: G-8.* `ApplicationController#enforce_launch_gate`.
While `:f202608_launched` is off, outside development, for non-admins: `/`
renders the coming-soon page and everything else 404s. Controllers descending
from `ActionController::Base` or `::API` directly (`/up`, `/internal/*`) are
outside it.

**homepage game** — *Serves: G-5.* `background_game.js` holds the rules, which
are made up and are not Empire's mechanics (G-3), and
`background_game_controller.js` draws them (D-87). A pretend game of Empire
plays on a hex map behind the homepage's text, one after another, entirely in
the browser: no real game's data, and no requests. The rules take a seed and
count steps, and the same seed on the same size of map always plays the same
game (`R-156`).
- 3 or 4 countries, each with two `s` sectors on an island of its own near a
  corner. They become `c` as the country breaks sanctuary, and it explores and
  designates the rest of its island. In about one four-country game in four,
  one country never breaks sanctuary, and nobody can attack it.
- Harbors launch ships after about 28 seconds, or 14 in a quick game. A ship
  heads for random points until it sights a rival, or 14 seconds later is told
  of one. Transports land on rivals and on empty islands; countries that touch
  fight across the border.
- About 20 seconds after the first ships, if three or more countries are
  playing, two sign a treaty against the largest. Allies don't fight each
  other. Most of the time the larger ally sends its transports to wait off the
  other's coast, then breaks the treaty and attacks, and the one betrayed may
  sign another with whoever is left. A treaty also ends when its two countries
  are the only ones left. The latest treaty signed or broken is the game's
  notice, until one of its two countries is beaten (`R-158`).
- From about 8 seconds after the first ships, a country with a working airfield
  sends planes out, one at a time. Each flies over land and sea to a rival's
  sector, bombs away most of its efficiency and flies home. A fortress it
  passes beside may shoot it down (`R-160`).
- A newly explored hex lights green and a battle lights its hexes red, a given
  hex at most once a second.
- It ends at `LENGTH`, or a few seconds after one country is left.

The page (`R-157`) opens on a quick game already 10 seconds in; the games after
it start from the beginning. When a game is over the land of the country with
the most brightens, then the map fades out and another starts. The game stops while the tab is hidden, and is dimmest behind the text.

Two lines of text say what is going on, and a hexagon is drawn for a few
seconds around each place they are about (`R-159`). The one at the top, above
the title, is the game's notice about treaties, and stays as long as the notice
does. The one along the bottom is the news. The most important headline waiting
is next: of minor ones the newest, dropping the rest, while major ones (capitals
taken, countries beaten) each get a turn. A nuclear strike shows at once, with a
much larger hexagon. A headline fades after 5 seconds if nothing follows it. A
small window leaves out the news and its hexagons, except a strike's. With
`prefers-reduced-motion: reduce` it is one still map from partway through a
game. It is hidden from screen readers and takes no pointer input.

**admin gate** — *Serves: G-8.* `Admin::BaseController`: a non-admin gets 404.
Covers `/admin/*`, including `mission_control-jobs` at `/admin/jobs`.

**admin anomalies** — *Serves: G-8.* (`R-82`). `AdminAnomalies.all`, listed
first on the admin dashboard, each finding linked to its game. It reads and
changes nothing. It finds:
- the game-containers service not answering within
  `ContainerManager::AVAILABILITY_TIMEOUT`, or answering that Docker doesn't
  (`ContainerManager#availability`, one finding for each case), or the
  gateway not answering
  `GET /up` within `EmpireGateway::UP_READ_TIMEOUT` (findings with no game,
  shown as "Site");
- when both answer, drift between game rows and containers from
  `GameReconciler`: a container left over from a game that no longer exists
  (shown as "Site"), a game whose container is gone, or a container running
  when its game is finished or stopped, or not running when it is pending or
  running; the list waits at most `ContainerManager::LIST_TIMEOUT`;
- from the same listing, a game container that crashed and was restarted by
  Docker's restart policy: one Docker is restarting now ("keeps crashing"),
  or one it restarted within `AdminAnomalies::RESTART_WINDOW`, with the count.
  A container started by request counts no restarts (Docker resets the count,
  checked 2026-10-22 on Rancher Desktop's Docker);
- a game whose `deity_locked_until` is in the past, which release would have
  set to nil, so a holder died without releasing;
- a running game whose `next_update_at` is more than
  `AdminAnomalies::UPDATE_GRACE` past, or whose `last_update_at` is older than
  `AdminAnomalies::STALLED_INTERVALS` times its `update_minutes`, plus the
  nights those take in (`Game#time_for_updates`, D-91);
- a running game whose `backup_uploaded_at` (or, before its first upload,
  `set_up_at`) is older than `STALLED_INTERVALS` update intervals, nights
  included as above, at least
  `AdminAnomalies::BACKUP_MINIMUM_WAIT`, with
  `AdminAnomalies::DEFAULT_UPDATE_INTERVAL` for a game with no
  `update_minutes`.

**admin weekly summary** — *Serves: G-8.* (`R-124`, `R-125`, D-73).
`GameReconciliationJob` passes its container listing to
`ContainerRestart.record`, which keeps a row for each game container whose
Docker restart count changed since its last row: the count, and how many
restarts are new (all of it when the count went down, since Docker resets it
when a container is started by request). `WeeklyAdminSummaryJob` mails every
admin `AdminMailer#weekly_summary` for the `AdminWeeklySummary::PERIOD` ending
when it runs: new restarts per game, the games created, started
(`Game#started_running_at`) and finished in it, and `AdminAnomalies.all` as it
reads at sending.

**admin recent players** — *Serves: G-8.* (`R-83`). The admin dashboard lists
every user with a session used within
`Admin::DashboardController::RECENT_PLAYERS_WINDOW` (`User.active_since`),
most recent first, with that time and the countries they hold.

**admin game people** — *Serves: G-8.* (`R-84`). Each game the admin
dashboard lists shows its countries' players and, separately, its
`Game#waiting_reservations`: active reservations whose player holds no
country there (every sign-up before the start; any the start couldn't turn
into a country after it). Preloaded, so the page's queries don't grow with
the number of games.

### 4.10 Play-page aids

**[D]** (D-56). All built: **game clock**, **command history**,
**linked coordinates**, **transcript links**, **hidden-tab alerts**, **sector inspector**,
**map layers**, **distribution layer**, **units on the map**, **map navigation**, **sector table**,
**warnings pane**, **budget pane**, **news and relations**, **while you were away**,
**question choices**, **first-session checklist** and **collapsible panes**. Each one shows, suggests or prefills (a button prefills through `command#prefill`); the player
still sends every command (D-57). None runs a command that costs BTUs (D-58,
`R-105`). They read only what the player's own
session can see (G-2), and any that asks Empire for data goes through a
per-country limited route like **map view** and refreshes after output or an
update lands, never on a timer (D-18). A pane whose first load failed retries
a few times on its own (`PANE_RETRY_LIMIT`), and a read refused by the pane's
rate limit (429 with `Retry-After`) is tried again after that wait, at most
`PANE_REFUSED_LIMIT` times in a row; both are recovery, not polling. A page in
a hidden tab skips its pane refreshes and refreshes once when shown (`R-134`).

The **Nation pane** and **command status line** rules below are parts of the
play page that D-56 doesn't list; they sit here beside the aids they appear with.

**game clock** — *Serves: G-4, G-5.* (`R-90`). A pane showing the turn, a
live countdown to the next update, and how often updates come.
```
render plays/_clock from games.turn, next_update_at, update_frequency, play_hours   (no Empire call; D-28)
the browser counts down to next_update_at (countdown controller); past it: "updating…"
GameStatusRefresher reads a turn or next_update_at different from the last reading, after commit
  → replace the pane (EmpireOutputBroadcast::CLOCK) on every country stream of the game
the first reading, when there was no turn before, announces nothing
```

**Nation pane** — *Serves: G-5.* (`R-109`, `R-110`, `R-127`). The play-page sidebar shows
the **nation view**'s country figures (`NationsHelper`), then one table per
unit kind. No value is cut off: a
value too long for its row wraps, and the sidebar reserves its scrollbar's width
(`scrollbar-gutter: stable`), so always-on scrollbars take no room from it.
```
last login (country "login") → <time datetime title=exact moment>:
  under 60 s → "just now"; under 60 min → "N minutes ago"; through 36 h → "N hours ago"
  beyond → AP-style month, day, 24-hour time ("Oct. 21 14:51")
server renders it in UTC (NationsHelper#friendly_time); local_time_controller.js
  (format "friendly") re-renders it in the browser's zone and every 30 s
unit tables: name (the type when unnamed), type, location, efficiency, mobility;
  the ship, plane and land unit tables also have the unit's number ("uid") and its fleet,
  wing or army letter ("fleet", "wing", "army"; empty in none)
a column heading sorts its table in the browser (sortable_table_controller.js), contacting nothing:
  descending first, then flips; kept in sessionStorage per table, re-applied after each refresh
```

**command status line** — *Serves: G-5.* (`R-112`). The app's own refusals —
a rate limit, a refused `execute` or redirection, a forbidden name, a gateway
error — appear in one line under the command field (`#command-status`,
`role="status"`), never in the transcript (D-61).
```
refused payload → replace #command-status with its text
the player sends the next command → command_controller.js clears it
```

**command history** — *Serves: G-5.* (`R-92`). Up and down arrows in the
command field step through the player's earlier command lines, as a terminal
does; down past the newest returns to the line they were typing. Answers to
questions aren't included.
```
at render: Command.history_lines(country) → the country's newest Command::HISTORY_LIMIT
  commands rows in this game, oldest first, a line identical to the one before it dropped
  (answers to questions are never stored as commands rows)
a line sent during the session is added in the browser, if it was a command, not an answer
stepping puts the cursor at the end of the recalled line; the first step keeps the typed line
```

**linked coordinates** — *Serves: G-5.* (`R-93`). A sector coordinate in
Empire's output becomes a link. A click scrolls the map to that sector and
then acts exactly as a click on its map cell would: it highlights it, shows
it in the **sector inspector**, and fills a sector argument as the **map cell click**
rule says. A range such as `-5:5,-3:3` is not linked. The text is
escaped before any link is added (`rails-html-safety`). Display only: nothing
is learned or stored from the match (D-17).
```
link x,y (optional minus signs, x+y even: every Empire sector has an even sum)
  in: batch lines (highlighted runs too), flash, inform, exit, restored scrollback
  not in: the player's echoed command, a question and its answer, a coordinate split across runs
  not when part of a range, a list or a decimal: preceded by a letter, digit, ":", ",", "." or "-";
    followed by a letter, digit or ":", or by ".digit", ",digit" or ",-"
each link is a <button> carrying the coordinate; a click finds the map cell, scrolls it into view,
  and runs the same activateCell path as a click on the cell (map_interaction_controller.js)
no map cell at that coordinate → nothing happens
```

**transcript links** — *Serves: G-5.* (`R-120`). Two more phrases in the
transcript are buttons. Empire's notice that its mailbox holds something
("You have a new telegram waiting ...", "[new tele]") puts `read` in the
command field and leaves sending to the player (D-57); `read` shows the
notices Empire writes itself, such as combat and market reports and a deity's
changes. "Messages pane", in the gateway's answer to `telegram`, `announce`,
`wall`, `flash` and `wire`, opens the Messages modal, where players' messages
are (D-40). Same places and escaping as **linked coordinates**.

**hidden-tab alerts** — *Serves: G-4.* (`R-94`). While the page is hidden, the
tab title counts unread messages and `flash` / `inform` payloads ("(2)
Play Empire"), cleared when the page is visible again. Browser notifications
for the same events, only after the player turns them on.
```
the server marks flash and inform lines data-alert (EmpireHelper::ALERT_KINDS), unless the
  player paused alerts, when the line still appears, unmarked; a message
  from another player arrives as a hidden data-alert element in #tab-alert-feed, outside the
  transcript, which the controller counts and removes; restored scrollback is never marked
page hidden + a marked line appended → count + 1, title "(N) <title>" (tab_alerts_controller.js)
page visible → count cleared, title restored
notifications: a checkbox in the Messages pane, kept in this browser's localStorage
  (pe-browser-notifications); when on, permission granted and the page hidden, each counted
  line raises one titled with the game name and a fixed body by kind, never Empire's text
```

**collapsible panes** — *Serves: G-3.* (D-92, `R-171`). The sidebar, the map and
the sector inspector each have a [-] at the top right that collapses them to a
blank bar with a [+], leaving the transcript and the command field.
```
sidebar → a bar at the left edge; map → a bar above the transcript; inspector → a bar at the right edge
map collapsed, inspector open → the inspector keeps its column, beside the transcript
at phone width every bar runs across the page
collapsed_panes cookie, for every game in that browser: the page is drawn from it and renews it
a collapsed pane is invisible, not removed: it still refreshes, keeps its scroll, and its modal still opens
```

**sector inspector** — *Serves: G-5.* (`R-95`). A panel always present to the
right of the map (below it at phone width) shows what the map pane already
carries for the selected sector, and the player's ships, planes and land units
there from the Nation pane (`SectorUnits`). Its one button besides the [-]
(**collapsible panes**), for a sector the player owns, prefills `designate x,y`. No new Empire call.
```
panel: inside the map dialog, so it shows inline and when the map is opened full-size;
  a fixed size, so the layout never moves, but never taller than the map's scrolling space
  beside it, so its bottom edge shows; beside the scrolling map, not in it; no close button
a cell click or a coordinate-link click that selects (the **map cell click** rule):
  one cell at a time, even while a question is open; re-applied after each map reload;
  a click on the cell already selected clears the selection (a coordinate link never does)
the selected cell is boxed in a dotted line, the same as the panel's border; a layer's
  fill still shows under it
selected cell owned by the player → the panel shows coordinates, designation (with any
  designation waiting for the next update, "- → h"), the designation's name on a line
  under its letter ("(harbor)", or "(→ harbor)" for one waiting; MapsHelper::designation_name
  shortens the names too wide for the column), then MapsHelper#map_cell_stat_groups:
  efficiency and mobility; civilians, military and unfree workers (and food, in a game
  with food); any other item above 0; the in-ground ore, gold, crude and uran (and fert
  first, in a game with food) under the sector table's labels (SECTOR_GROUND_COLUMNS);
  two label/value pairs to a row under short labels (Eff, Civ, Uw, Lcm; the full name on
  hover), fitting with no scrolling either way; all from the cell's data-sector; no request
an owned sector's hover shows the same figures, labels and order, a group to a line,
  with the designation's name on a line under the designation, as in the panel, or
  "becomes h at the next update" there instead when a change is waiting
an owned sector's figures are followed by "Distributes to x,y" when its center is another
  sector, and "Thresholds" with each threshold above 0 under the same short labels
  (the **distribution layer**)
selected cell in sight but not owned → "Sector x,y" and "In sight", nothing more of its own
selected cell out of sight (remembered, or never seen) → "Sector x,y" alone
any selected cell with the player's units → under the rest, as more of the same panel,
  which scrolls as a whole: ships, then planes, then land units, each kind with a heading
  per group in order of the letter, a before A ("Fleet a", "Wing a", "Army a"), then its
  units in none ("No fleet", "No wing", "No army"); each heading has a triangle that folds
  its units away and back, and a folded group stays folded, by title, while the page is
  open; each unit indented under its heading, by number, type and any name (#3 destroyer
  "Ariadne"), in number order, with Eff, Mob and Tech and notes, its figures as the
  sector's figures are
  a plane or land unit aboard a ship or land unit (its `ship` or `land` column) is listed
  only in its carrier's notes
  ship: Spd, Rng and Fir as `sstat` prints them (a Rng or Fir of 0 left out), then each item it
    carries or its type can carry as load/capacity ("Food 12/60"); notes for the planes and
    land units aboard with what the type holds ("holds 4 planes, 1 helicopter", or "none"
    aboard); a ship of a type the country's tech can't see shows only what it carries
  plane: Rng (the range it is set to fly), Hard (hardened in a silo, if above 0); notes for
    a nuke it carries (the nuke's `plane` column) and its flags (launched, geosynchronous,
    nuke set to airburst)
  land unit: Fort (fortification), Ret (the efficiency it retreats below, `morale`), the
    items it carries; notes for the planes and land units aboard
  every unit: notes for "Stopped: no repairs or production until the update" (`off`), its
  mission and area, and for a ship or land unit its retreat path and conditions
  from the Nation pane's data, so empty until that pane first loads
nothing selected → the panel is empty, at the same size
the Designate button prefills designate x,y; it never sends, and is disabled while a
  question is open
Escape in the panel leaves it alone (a full-size map closes as usual)
```

**map layers** — *Serves: G-5.* (`R-96`). A row of icon buttons above the map
(`MapsHelper::MAP_LAYERS`), each named on hover, colors each owned sector by
none (the default), efficiency, mobility, civilians, military or food, from the
cell's own `data-sector`; the last, Distribution, colors nothing and draws the
**distribution layer** instead. Exactly one is pressed. Food is offered only while
the game uses food (`Game#uses_food?`, D-71). Efficiency
shades against 100 and mobility against 127; civilians, military and food
against the largest owned sector. The choice is kept in the browser
(localStorage `pe-map-layer`); a kept choice the game doesn't offer falls back
to none. No request is made, except by the **distribution layer**.

**distribution layer** — *Serves: G-5.* (`R-129`, D-58, D-77). Choosing the
Distribution layer draws, over the map, each of the player's sectors that
distributes to another as an amber line (`--pe-route-distribution`) along the
route to its center, with an arrowhead there. The routes are Empire's own
`bestpath`, read live on the player's session when the layer is chosen (no BTU
cost) and drawn again from that answer when the map reloads or zooms.
```
choosing the layer (or a page load with it kept):
  GET distribution_routes → DistributionRoutesController (rate limited per country)
    EmpireGateway.distribution → the gateway's **distribution view**
    → {routes: [{x, y, dist_x, dist_y, path}]}; {routes: null} on any gateway error
  each route with a path → a line through its sectors, arrowhead on the center
  each route with no path (no owned path, or one too long to print) → a cross on the sector
choosing another layer removes the routes; a later answer replaces an earlier one
an owned sector's hover and the **sector inspector** show its center when it is another
  sector ("Distributes to 0,0") and each threshold above 0 under the panel's labels (MapsHelper#map_cell_distribution:
  the `xdump sect` field `<item letter>_dist`), from the map's own data
```

**units on the map** — *Serves: G-5.* (`R-97`). The ships, planes and land
units in the Nation pane's tables (the player's own `xdump` rows, as **nation
view** reads them) are drawn as one rectangle per kind per sector, in a corner
(ships top left, planes top right, land units bottom left), labeled with the
units there. Nukes are not drawn, and neither is a
unit in a sector the map has no cell for. A unit's location in the Nation pane
is a linked coordinate that also highlights its kind's marker. Markers appear
once the Nation pane has loaded. No request is made.

```
marker color: military if any unit there is a military type, else economic
  military type, from the type's own `<table>-chr` row (`NationsHelper#unit_military?`):
    ship  — frnge > 0, or any flag of NationsHelper::MILITARY_SHIP_FLAGS
    plane — any flag of NationsHelper::MILITARY_PLANE_FLAGS
    land  — no flag of NationsHelper::ECONOMIC_LAND_FLAGS
    a type the country's tech can't see (no flags from **nation view**) — military
marker fill: hollow if any unit there has effic < 100, else solid
  (Empire doesn't tell damaged from unfinished, so a new unit is hollow until built)
the label says military or economic, and whether any is below 100% efficiency
the sector's own hover (anywhere on the cell) lists its units, and each marker's label its
  kind's (SectorUnits); a marker has no hover of its own, so one tooltip shows:
    ships, then planes, then land units: one line per fleet, wing or army in this sector
      ("fleet a: 2 destroyers, cargo ship", "wing a: 2 Sopwith Camels"), then that kind's
      units in none on a line with no label; group letters are case-sensitive
    within a line, named ships by name, then the rest by type (Empire's short code
      dropped) with a count, each alphabetical; a type whose last word takes no plain
      plural (SectorUnits::NO_PLURAL) counts as "2 infantry units"; no unit numbers
    a plane or land unit aboard a ship or land unit is left out; a marker whose units are
      all aboard says so
  the hover wraps a long line and stays on screen
```

**map navigation** — *Serves: G-5.* (`R-98`). Buttons zoom in and out
(`ZOOM_STEPS` in `map_interaction_controller.js`) and "Show capital" centers on
the capital (the Nation pane's `xcap`/`ycap`, else the first owned `c`
sector). An icon button at the end of the row opens the map full-size; it is
hidden once the map is. The row of layer, zoom, capital and full-size buttons
stays in view above the map, which scrolls with the sector table beneath it,
inline and full-size alike. The map
scrolls; a mouse drag also moves it, and a drag never counts as a click on a
cell. Over the map the pointer is a pointing hand, since a click selects a
sector, and the map's text can't be selected. They change
only the view, in the browser, in both the sidebar map and the modal. No
keyboard shortcuts (D-59).

**sector table** — *Serves: G-5.* (`R-99`). A sortable table of the
player's own sectors, in place of reading `census`, `commodity` and `resource`
output side by side. It sits under the map inside the map pane and is drawn
from the same `xdump sect` read the map makes, so it adds no Empire read and
refreshes with the map. Columns are `MapsHelper::SECTOR_TABLE_COLUMNS`, in the
**sector inspector**'s order, without Food and Fert in a game without food; the
coordinate is a linked coordinate (a click selects the sector without scrolling
the pane, so the reader stays at the table), and the designation column shows a change
waiting for the next update as "- → h". A column heading sorts descending, and a
second click on it ascending (then toggles), in the browser
(`sortable_table_controller.js`), contacting nothing. The sort is
kept in `sessionStorage` and re-applied after each map refresh.

**warnings pane** — *Serves: G-5.* (`R-100`). Empire's own `starvation`
report, shown as Empire printed it (G-3: Empire does the calculation; D-17:
nothing is parsed), and only when it names something that will starve. It
names the turn the report is from, so an old report reads as old.
```
starvation (costs no BTUs): StarvationReadJob, one per claimed country, enqueued by
  GameStatusRefresher when the turn advances
  skipped if this country was read within StarvationReadJob::MIN_INTERVAL
  runs `starvation` on the country's own session (never a deity session)
  stores output, game turn and time on the country, then replaces the pane over the country's stream
  a refused read (player mid-question, gateway down) keeps the earlier output, labeled with its own turn
  never runs in a game that doesn't use food (Game#uses_food? false, D-71)
shown only when the stored output has a " will starve " line (Country#starving?): Empire's text,
  escaped, one line per row, sector coordinates as the buttons of linked coordinates (R-93),
  headed "as of turn N" or "turn unknown"
otherwise the pane says "(none)"
```

**budget pane** — *Serves: G-5.* (`R-121`). The player's latest `budget`
output, laid out for the sidebar, with the turn it is from. Budget costs a
BTU, so the page never runs it (D-58); it fills when the player types it.
Once its budget is `Command::BUDGET_RELOAD_TURNS` turns old, or its turn is
unknown, a Reload (1 BTU) button under the turn only puts `budget` in the
command field; the player sends it (D-57).
```
shown from the country's latest `commands` row whose first word is a prefix of `budget`
  (minimum length from `EmpireCommands::PrefixResolver`), with that row's turn
CommandJournal.record of such a row → replace #budget-pane over the country's stream
the turn advancing → replace #budget-pane on each playing country's stream, so Reload can appear
Reload is clickable only while the command field is empty and no question is open
  (command_controller.js, emptyOnly targets)
BudgetReport.parse reads the rows budget prints (src/lib/commands/budg.c), only to arrange them (D-17):
  Expenses, then Income ("Income from " dropped), each row's name over what it counts
    and its amount on the right, each group ending in its Total;
  then Balance forward, Estimated delta, Estimated new treasury;
  amounts grouped by thousands, keeping Empire's sign; budget's going-broke lines in danger color
any line budget doesn't print → Empire's text, escaped, one line per row,
  sector coordinates as the buttons of linked coordinates (R-93)
headed "Budget", with "turn N" beside it when the row's turn is known;
before any output, "(unknown - command budget)", the word a button that fills the command field
```

**news and relations** — *Serves: G-5.* (`R-101`). A short list of recent
headlines from the player's own `xdump news`, and the relations the player's
own `xdump relat` shows, which Empire masks the way it would for that country.
```
NewsRelationsController (one request, the player's own session, rate limited per country):
  news: NewsHeadlines.recent — the newest HEADLINE_LIMIT world headlines, newest first, worded with country names
    a name change by the deity (how this app claims and renames countries) reads "A country is claimed or renamed"
    hovering a headline shows when it happened (first and latest if repeated), in the viewer's zone; here and in **while you were away**
  relations: `xdump relat` via the gateway's own-relations read (PlayerRelationsView);
    RelationsSummary gives, per other country, the stance held toward them and back,
    in Empire's words ("at-war" read as "at war"); a value Empire masks (-1 under the HIDDEN option) reads "unknown"
  each half on its own: sanctuary → "appears once you leave sanctuary"; a failed read blanks only its half
refreshes with the other panes after output or an update, never on a timer (D-18)
```

**while you were away** — *Serves: G-4, G-5.* (`R-102`). When a player opens
the play page after missing updates and something happened to them: messages
that arrived, or headlines naming their country since. The turns missed are
the heading's context, not news of their own. **[D]** `last_seen_turn` and
`last_seen_at` on the country record the turn and the moment the player last
had the page open.
```
play page load:
  summary = AwaySummary.for(country, game)   # from the stored last_seen_*
  country.mark_seen!(turn: game.turn)        # then record this visit
  no summary when last_seen_turn or game.turn is nil, or game.turn <= last_seen_turn
missed: turns last_seen_turn + 1 through game.turn
messages: deliveries to this country created after last_seen_at, sent by another country, read or not
headlines: read once, after the other panes (data-pane-once), by AwayHeadlinesController:
  `xdump news` and `news-chr` on the player's own session (0 BTUs, never a deity session)
  keep items whose actor or victim is this country and whose time + duration >= last_seen_at
  word each with its first news-chr wording, %s = the victim's name
  none, sanctuary refusal, or other refusal → an empty frame
shown only when messages arrived or the headlines frame holds a headline (CSS :has on
  pe-away--quiet); heading "While you were away (turns N–M)"; no line for zero messages
page open: seen_controller.js posts to SeenController every minute and on pagehide → mark_seen!,
  so a player watching an update live has not missed it
Dismiss hides the section; the load already recorded the visit, so it stays gone
```

**question choices** — *Serves: G-5.* (`R-103`). When the open question has a
fixed set of answers (yes/no, or one of a list), they show as buttons next to
its plain-English meaning. A button fills the answer field; the player sends
it.
```
choices come from the PromptTranslator rule that matched: each lists, as label and exact
  text, the answers the C code reading the answer accepts, not what the wording suggests
  (a question that accepts only a lowercase letter gets lowercase)
no list on the rule → no buttons; an empty answer is never offered as a button
each button: command#prefill with the choice text (fills and focuses the field, never sends)
```
Covered so far: yes/no confirmations, the per-unit attack and move-in question
(y, n, Y, N, q), and short one-letter lists such as relations, bombing kind,
loan replies and ship/land/plane.

**first-session checklist** — *Serves: G-5.* (`R-104`). A sidebar pane
listing the opening moves from the `how-to-play-empire` skill
(`FirstSessionChecklist::STEPS`): break, the sector table, explore,
designate, move, budget. Each is ticked from what the site has stored for the
country. **[D]** A dismissal time on the country (`checklist_dismissed_at`)
keeps it dismissed on every device. **[D]** The sector table step has no
button: the player has to scroll the map pane down to the table themselves.
**[D]** The move step counts only civilians moved into a sector the player
designated, not a move anywhere.
```
typed(c)  ⇔ a commands row for this country whose first word w has
            len(w) >= PrefixResolver.minimum_abbreviation(c) and c starts with w
break, explore, designate, budget done ⇔ typed(the step's command)
sector table done ⇔ sector_table_viewed_at is set
move done ⇔ some row typed(move), its item word starts with "c", its output has "mob left in",
            and its destination (a coordinate, or the typed path walked from its source)
            lies in the coordinate or rectangle of an earlier row typed(designate)
            — a path answered at Empire's prompt, or a designation by radius, realm or selector, isn't read
visible   ⇔ checklist_dismissed_at is nil and some step is not done
CommandJournal.record, unless dismissed → replace #checklist-pane over the country's stream
a step with a command: its name is a button drawn as a link → command#prefill "<command> " (fills, never sends)
while visible and sector_table_viewed_at is nil, the play page watches the map pane's scroll (and the page's):
  a scroll that brings the end of the open sector table into view → POST play/sector_table_view, once
  SectorTableViewsController sets sector_table_viewed_at on the player's own country, once
  → replace #checklist-pane over the country's stream; 204
  a table already in view at load ticks nothing until the player scrolls
Dismiss → ChecklistDismissalsController sets checklist_dismissed_at on the signed-in player's own country
never contacts Empire
```

### 4.11 Pages

**times on pages** — **[D]** *Serves: G-5, G-8.* (`R-113`, D-63). Every
time a page shows, on player and admin pages alike, is in the viewer's
browser zone: `local_time_tag` renders a `<time>` with the UTC text, which
`local_time_controller.js` rewrites in the browser (format `time` for a time
of day alone); `human_timestamp` adds Rails' relative phrase; the Nation
pane's last login uses its own friendly format (**Nation pane**). Without
JavaScript the UTC text stays. A relative time ("3 hours ago") or a countdown
needs no zone. Views never format a time themselves. Mail has no browser
zone, so it gives times in UTC.

**display name** — **[D]** *Serves: G-6.* (`R-116`, `R-118`, `R-123`, D-65, D-66, D-69).
A player's public name, set on the account page (`AccountsController`). The
forum shows it as the author, and a player sets one before posting
(`DisplayNameRequired`). A running game's pages name players only by country;
a finished game's standings show each country with its player's display name
(`GamesHelper#player_names`). No player page shows an email address.
```
set (signed-in player): refused once display_name is set — "ask an admin"
  squish spaces; NameFormat::PATTERN, as country names (D-70)
  length User::DISPLAY_NAME_LENGTH, at least 3 [D, D-66]
  unique ignoring case (index on lower(display_name)) [D, D-66]
  not in User::RESERVED_DISPLAY_NAMES [D, D-66]
  no word beginning with one on either moderation list, like a ship name; checked only when it changes [D, D-66]
an admin changes or clears it at /admin/users (Admin::UsersController, R-123), with the same checks;
  a cleared name means the player chooses again before their next post
```

**player record** — **[D]** *Serves: G-7.* (`R-116`, D-65). The account page
shows how many games the player has started, finished and won, worked out
from their countries each time (`User#games_started_count`,
`#games_finished_count`, `#games_won_count`); nothing is stored.
```
started  = countries held (a country is claimed only as its game starts, or while it runs)
finished = those whose game is finished
won      = finished games where the player's country is first in the standings and alone
           there (more sectors than the next); a tie at the top is nobody's win (D-33)
```

---

## 5. Background actors

None of these is a player. What any of them reads through a deity session
must not feed a player's view (G-2), except the turn and next update
`GameStatusRefreshJob` writes for the game clock; `StarvationReadJob` reads
through the player's own session instead.

| Actor | When | Sees | Writes |
|---|---|---|---|
| `GameProvisionJob` | after create; again while the container boots | the game-containers service | config files, container, `container_name`, `empire_host` |
| `GameSetupJob` | after the container is ready | deity session | countries, game |
| `GameStartJob` | at `starts_at` | reservations; deity session through claim | countries, game status, started mail |
| `GameReminderJob` | at `starts_at` − offset | reservations | mail, `reminded_at` |
| `GameStatusRefreshJob` | every minute for games whose update is due; hourly for all | `xdump game`, `xdump updates` | `turn`, `next_update_at`, `last_update_at`; the game clock; queues `StarvationReadJob` when the turn advances |
| `WorldSnapshotCaptureJob` | every minute | the decoded world, deity | world snapshots |
| `GameEvaluationJob` | every minute; the world once per turn | the decoded world, deity; the latest snapshot when that read fails | `ending_checked_turn`, `idle_warned_at`, idle warning mail, finish, finished mail to each player |
| `GameReconciliationJob` | every 10 minutes | the game-containers service's container list | logs, Sentry, container restarts |
| `WeeklyAdminSummaryJob` | Mondays 13:00 UTC | container restarts, games, the dashboard's findings | mail to each admin |
| `BackupUploadJob` | every 10 minutes | backup volume | R2 |
| `BackupFreshnessJob` | every 10 minutes | container logs | logs, Sentry |
| `ScrollbackSweepJob` | every 2 minutes | scrollbacks | scrollbacks |
| `SliceRenderJob` | on demand | snapshots | the GIF |
| `StarvationReadJob` | when the turn advances, per claimed country | the country's own session | `starvation_*` on the country; the warnings pane |
| `GameContainerStopJob` | after **finish game**; retried while Docker refuses | the game-containers service | stops the container |
| `GameContainerRemovalJob` | after **admin destroy** | the game-containers service | removes the container and its volumes |
| `GameBackupRemovalJob` | after **admin destroy** | R2 | deletes the game's archives |
| Gateway keepalive | every `EMPIRE_KEEPALIVE_SECONDS` | — | `version`, output dropped |

Schedules are in `config/recurring.yml`. Development runs only `GameStatusRefreshJob`, so a local game's clock moves.

---

## 6. Numbers [T]

The code constant is the source. Refer to these by name.

| Constant | Value | Unit | What it bounds |
|---|---|---|---|
| `GameOptions::DEFAULTS` | world 72×36, 60 ETU/update, 640 BTUs, blitz off, no food, 120 min updates, 6 countries, 34 sectors per country, 10% mountains, coasts 10% jagged, 2 small islands of 2 sectors, open around the clock, 240 min reminder | | a new game's defaults |
| `GameOptions::PAST_START_LIMIT` | 1 hour | time | how far in the past a start time may be and still mean "start now"; earlier is refused |
| `GameOptions::MIN_HOME_ISLAND` | 6 | sectors | the smallest home island in any game, once the small islands have their share |
| `WorldLand::SPACING` / `SHORE` / `TALL_LOSS` | 0.88 / 2.3 / 0.18 | | the most land per country fairland reliably places (**choose land**) |
| `WorldLand::ISLAND_ROOM` | 4 | sectors | the least room a small island takes, for the shore around it |
| `GameOptions::BACKUP_KEEP` | 288 | archives | archives kept on the volume and in R2 |
| `GameBackupRemovalJob::WAIT` | 5 | minutes | between destroying a game and deleting its archives, so an upload under way finishes first |
| `Country::EMPIRE_PASSWORD_LENGTH` | 16 | characters | generated Empire passwords |
| `NameFormat::MAX_LENGTH` | 19 | characters | longest display name or country name (D-70): Empire's own, from its `char[20]` |
| `Country::NAME_LENGTH` | `NameFormat::MAX_LENGTH` | characters | a country name |
| `GameContainers::Docker::MEMORY_LIMIT` / `CPU_LIMIT` | 64m / 1.0 | | one game container; a ceiling, not a reservation |
| `Game::MAX_PENDING_OR_RUNNING_GAMES` | 20 | games | pending or running games across the site before a player's create is refused (D-85) |
| `Game::IDLE_WARNING_AFTER` / `IDLE_END_AFTER` | 7 / 10 | days | without a command before a running game's creator is warned, and before it is ended |
| `Game::PLAYER_CREATIONS_PER_DAY` | 5 | games per 24 h | games one player can create, ended or not |
| `users.max_pending_or_running_games` default | 2 | games | one player's pending or running games; per user, from the console |
| `PlayerGameCreation::BOUNDS` | countries 1..20, width and height 16..128, sectors per country 10..1000, mountains 0..30%, jagged coasts 0..50%, small islands 0..6 of 1..10 sectors, update 10..10080 min, ETU 1..1000, BTUs 1..10000, reminder 0..10080 min | | a player's choices for a new game |
| `PlayerGameCreation::MAX_SIDE_RATIO` | 2 | | how many times one side of a player's world can be the other |
| `PlayerGameCreation::EARLIEST_START` | 10 | minutes | how soon a player's game can start; a player must choose a start |
| `PlayerGameCreation::LATEST_START` | 30 | days | how far ahead a player can set the start |
| `PlayerGameCreation::START_CLOCK_SLACK` | 15 | seconds | taken off `EARLIEST_START` on the server, for the browser's clock and the request's travel |
| `GameOptions::DEFAULT_START_AHEAD` / `DEFAULT_START_ROUNDING` | 1 hour / 10 minutes | | the new-game form's start when it loads, on both forms |
| `background_game.js` `LENGTH` / `STEPS_PER_SECOND` | 120 s / 4 | | the longest **homepage game**, and how fast it plays |
| `Game::NAME_LENGTH` | 4..30 | characters | a new game's name; the minimum also rules out `new` and other routes under `/games` |
| `Game::RESERVED_NAMES` | names that could pass for an official game or a site page (`admin`, `official`, `empire`, `signup`, …) | | names a new game can't take, compared with hyphens and digits removed |
| `GameContainers::DEV_PORT_BASE` | 20000 | port | plus the game's id: its Empire port on 127.0.0.1 in development |
| `GameProvisionJob::READY_WAIT` × `READY_ATTEMPTS` | 5 s × 24 | | waiting for a new container to accept connections |
| `GameSetupJob` retry | 30 s × 5 | | gateway unavailable during setup |
| `EMPIRE_KEEPALIVE_SECONDS` | 300 | s | keepalive interval |
| `Session#send_line` / `#run` `wait_timeout` | 5 | s | waiting for a turn on a session |
| `Session#run` `timeout` | 30 | s | waiting for a reply |
| `EmpireGateway::OPEN_TIMEOUT` / `READ_TIMEOUT` | 2 / 10 | s | Rails → gateway |
| `EmpireGateway::VIEW_READ_TIMEOUT` | 25 | s | every view read: map, nation, distribution, news, own relations, and the deity table reads |
| `Empire::DistributionView::MAX_ROUTES` | 400 | sectors | `bestpath` reads in one **distribution view**; sectors past it get no route |
| `EmpireGateway::SETUP_READ_TIMEOUT` / `SNAPSHOT_READ_TIMEOUT` | 60 / 60 | s | setup commands, world capture |
| web role `RAILS_MAX_THREADS` (`config/deploy.yml`) | 10 | threads | one Puma process's threads, and its database pool |
| `GatewayReadSlots::RESERVED_THREADS` | 2 | threads | web threads pane reads never take (**pane read slots**); `SLOTS` is the rest, at least 2 |
| `PlaysController` strict / relaxed limits | 3 / 20 per 10 min | per country per command | free commands |
| `PlaysController` listing limit | 100 per 10 min | per country, all listing commands together | free maps and listings |
| `PaneRateLimit::LIMIT` | 12 per min | per country, per pane | map, nation, and news and relations reads |
| `PaneRateLimit::RETRY_AFTER` | 10 | s | the `Retry-After` on a pane refresh the limit refuses |
| `AwayHeadlinesController` limit | 6 per min | per country | **while you were away** headline reads |
| `RoutePreviewsController` limit | 30 per min | per country | **path from Empire** requests |
| `DistributionRoutesController` limit | 6 per min | per country | **distribution layer** reads, each up to `MAX_ROUTES` Empire commands |
| `JoinsController` limit | 5 per min | per player | **join until sanctuary ends** attempts, each a deity-session rename |
| `RoutePreviewsController::COORDINATE_LIMIT` | 100000 | | largest coordinate, either sign, a route preview accepts; beyond it, 400 |
| `Forum::ThreadsController::THREAD_LIMIT` | 3 per hour | per player | new forum threads |
| `Forum::PostsController::POST_LIMIT` | 10 per 10 min | per player | forum replies |
| rack-attack `forum/ip` | 30 per 10 min | per address | all forum writes |
| `command_controller.js` `paneReloadInterval` | 6000 | ms | pane refresh throttle |
| `command_controller.js` pane load fallback | 8000 | ms | a frame that never reports loading |
| `command_controller.js` `PANE_RETRY_FIRST_MS` / `PANE_RETRY_MAX_MS` | 15000 / 120000 | ms | retry of a pane whose first load failed, doubling up to the maximum; the pane says "Couldn't be read just now. Trying again shortly." meanwhile, and a pane that loaded once keeps its content through a refused refresh |
| `command_controller.js` `PANE_RETRY_LIMIT` | 5 | retries | timed retries of a pane that never loaded; after them it says it will be tried again after the next command, and waits for that refresh (D-18) |
| `command_controller.js` `PANE_REFUSED_LIMIT` | 6 | retries | reads of a pane after its rate limit refused one, each after the `Retry-After` wait; counted again from the next refresh after output (D-18) |
| `EMPTY_ANSWER_DELAY_MS` | 800 | ms | before Enter on an empty line answers a question |
| `StarvationReadJob::MIN_INTERVAL` | 30 | s | shortest gap between one country's automatic `starvation` reads (**warnings pane**) |
| `NewsRelationsController::HEADLINE_LIMIT` | 8 | headlines | how many recent headlines **news and relations** shows |
| `Command::BUDGET_RELOAD_TURNS` | 5 | turns | how old the latest budget is before the **budget pane** offers Reload |
| `Command::HISTORY_LIMIT` (mirrored as `HISTORY_LIMIT` in `command_controller.js`) | 100 | lines | **command history** kept for the up arrow |
| `command_help_controller.js` `debounceMs` | 250 | ms | the pause before an `info`/`help` line asks for its manual page |
| `Scrollback::SWEEP_THRESHOLD` | 4 | KB | moving `recent` into `archive` |
| `WorldSnapshot::FULL_INTERVAL` | 10 | snapshots | full snapshot spacing |
| `BackupFreshnessJob::GRACE_PERIOD` | 5 | min | after an update before alerting |
| `DeitySession::HOLD` | 5 | min | a deity lock holder's longest hold (setup asks for 30) |
| `DeitySession::WAIT` / `PAGE_WAIT` | 30 / 5 | s | waiting for a game's deity lock, from a job / a page |
| `AdminAnomalies::UPDATE_GRACE` | 5 | min | past `next_update_at` before a game counts as stopped |
| `AdminAnomalies::STALLED_INTERVALS` | 3 | update intervals | with no update before a game counts as stopped |
| `Admin::DashboardController::RECENT_PLAYERS_WINDOW` | 7 | days | how far back the recent-players list looks |
| `AdminAnomalies::BACKUP_MINIMUM_WAIT` | 30 | min | the shortest wait before a missing backup counts |
| `AdminAnomalies::DEFAULT_UPDATE_INTERVAL` | 1 | day | interval assumed for a game without `update_minutes` |
| `AdminWeeklySummary::PERIOD` | 1 | week | how far back the weekly admin summary reaches |
| `AdminAnomalies::RESTART_WINDOW` | 1 | hour | how recently Docker must have restarted a crashed game container for the dashboard to report it |
| `User::DISPLAY_NAME_LENGTH` | 3..`NameFormat::MAX_LENGTH` | characters | a display name |
| `ContainerManager::AVAILABILITY_TIMEOUT` | 3 | s | before the game-containers service counts as unreachable; the service gives `docker info` the same (`GameContainers::Docker::AVAILABILITY_TIMEOUT`) |
| `ContainerManager::LIST_TIMEOUT` | 10 | s | listing game containers, which the admin dashboard waits on |
| `EmpireGateway::UP_READ_TIMEOUT` | 2 | s | the gateway's health check |
| `WorldPicture::SIZES` / `USUAL_SIZE` | 2..10 / 5 | rows | how far an embed's or slice's window reaches above and below its center |
| `WorldPicture::COLORS` | 8 | colors | country colors before they repeat |
| `WorldPicture::HOLDINGS` | see the constant | points, amount | how much each thing in a country's sector brightens it, and how much of it counts as plenty |
| `WorldPicture::RICHEST` | 3 | resources at 100 | ground as rich as the map can show |
| `WorldPicture::LEVEL_STEP` | 5 | of 100 | the smallest change in a sector's brightness |
| `WorldMovie::MOST_HEADLINES` | 3 | headlines | a turn, in the replay |
| `world_movie_controller.js` `MOVIE_MS`, `FASTEST_TURN_MS`, `SLOWEST_TURN_MS` | 40000; 70; 700 | ms | about how long a replay lasts, and the limits on one turn |
| `Slice::MAX_TURNS` | 100 | turns | the most one slice covers |
| `Slice::MOST_PER_GAME` | 200 | slices | the most a game can have |
| `ForumPost::MAX_LENGTH` | 10000 | characters | a forum post |
| `ForumThread::MAX_TITLE_LENGTH` | 150 | characters | a forum thread's title |
| `SliceRenderer::SCALE` / `FRAME_MS` | 1.8 / 500 | px per unit / ms | slice frame size and pace |
| econfig `m_m_p_d`, `max_idle` | 1440, 1440 | min | Empire's own daily-time and idle limits, turned off |

---

## 7. Interface

### 7.1 Rails routes for players and visitors

| Route | Who | Does |
|---|---|---|
| `GET /games` | signed in | pending (set up), running and finished games |
| `GET /games/new`, `POST /games` | signed in | **player creates a game** |
| `GET /games/:name` | finished: anyone; else signed in | facts, roster; the final map with its **replay**, and standings, each country with its player's display name, when finished; to its creator, the end form |
| `POST /games/:name/ending` | the game's creator, pending or running game | **creator ends a game** |
| `GET/POST /games/:name/rename` | owner, flag on | **free rename** |
| `POST/DELETE /games/:name/reservation` | signed in, pending game | **reserve / cancel** |
| `POST /games/:name/join` | signed in, running game | **join until sanctuary ends** |
| `GET /games/:name/play` | owner | the play page; opens the session |
| `POST /games/:name/play/input` | owner | **play input** → 204 |
| `GET /games/:name/play/transcript?after=` | owner | **missed output** → `{from, to, lines, prompt, panes}` (JSON); opens no session |
| `GET /games/:name/map`, `/nation` | owner | **map view**, **nation view** (Turbo frames `map-pane`, `nation-pane`) |
| `POST /games/:name/play/seen` | owner | the play page's heartbeat for **while you were away** → 204 |
| `POST /games/:name/play/checklist_dismissal` | owner | dismiss the **first-session checklist** (Turbo Stream) |
| `POST /games/:name/play/sector_table_view` | owner | the player scrolled to the sector table (**first-session checklist**) → 204 |
| `GET /games/:name/away_headlines?since=` | owner | headlines for **while you were away** (Turbo frame `away-headlines`) |
| `GET /games/:name/news_relations` | owner | **news and relations** (Turbo frame `news-relations-pane`) |
| `POST /games/:name/route_preview` | owner | **path from Empire** → `{path}`, or `{path, unreachable}` with `explore` (JSON); 400 bad coordinates, 429 over the limit |
| `GET /games/:name/distribution_routes` | owner | **distribution layer** → `{routes}` (JSON); 429 over the limit |
| `GET /games/:name/command_help?input=` | owner | the manual page for `info`/`help <topic>`; for any other line, `CommandHelp.payload` (**command help**) (JSON) |
| `GET/POST /games/:name/messages`, `POST …/read`, `…/pause_alerts`, `…/mask` | owner | inbox, **sent list**, **send message**, mark read, pause or resume alerts, toggle mask |
| `GET/PATCH /account` | signed in | the player's **display name** and **player record** |
| `POST /games/:name/messages/:id/block`, `/unblock`, `/report` | owner | **block**, **report** |
| `GET /games/:name/snapshots`, `/snapshots/:turn`, `/timeline`, `/movie` | **see history** | snapshots, **replay** with each turn's commands, the replay's data (JSON) |
| `GET /manual`, `/manual/:name` | anyone | **manual** |
| `GET /credits` | anyone | **credits page** |
| `/forum/...` | read: anyone; post: signed in | **post to the forum** |

### 7.2 Admin routes (`/admin`, 404 for non-admins)

Dashboard; moderation queue and resolve; games index/new/create/show/destroy,
start, stop, finish (with a reason), nations (decoded, no `passwd`), schedule
edit; forum categories; players index and display name edit (**display name**);
`/admin/jobs` (mission_control-jobs).

### 7.3 Internal routes (gateway → Rails, shared secret)

| Route | Does |
|---|---|
| `POST /internal/games/:name/countries/:country/output` | **receive output** → 204, or 422 for an unknown kind |
| `GET /internal/games/:name/connection` | host, port, game options; never a password |

### 7.4 Gateway API (Rails → gateway, shared secret except `/up`)

| Route | Does | Errors |
|---|---|---|
| `GET /up` | process is up | — |
| `GET /games/:g/sessions` | list a game's sessions | |
| `POST /games/:g/sessions` `{country, password, deity, journal_after}` | **open session** → 201 | 400, 502 bad login |
| `POST …/sessions/:id/input` `{line}` | **send line** → 202; output arrives by **receive output** | 404, 422 refused |
| `POST …/sessions/:id/command` `{line, timeout}` | **run** → the batch | 423 question open, 504 timeout |
| `GET …/sessions/:id/map`, `/nation`, `/news` | **map view**, **nation view**, the headlines of **while you were away** (`NewsView`) | 409 sanctuary |
| `GET …/sessions/:id/distribution` | **distribution view** | 409 sanctuary |
| `GET …/sessions/:id/own-relations` | **news and relations**: the session's own `xdump relat`, as Empire masks it (`PlayerRelationsView`) | 409 sanctuary |
| `GET …/sessions/:id/nations`, `/relations`, `/world` | **deity table reads** | 403 non-deity |
| `DELETE …/sessions/:id` | close → 204 | |

A session is described as `{id, game, country, deity, phase, awaiting,
question, command, btus, opened_at}`, where `btus` is the count from the last
command prompt. Never a password.

### 7.5 Game-containers API (Rails → game-containers, shared secret except `/up`)

Each route names a game by its id; the service turns that into
`playempire-game-<id>` and refuses everything else (`R-89`). Called only
through `ContainerManager`.

| Route | Does | Errors |
|---|---|---|
| `GET /up` | process is up | — |
| `GET /docker` | `{available}`: whether Docker answers | |
| `GET /containers` | every labeled container: `{id, name, labels, status, restart_count, restarting, started_at}`; status is `running`, `restarting` or `exited`, and the restart fields say what Docker's restart policy has done since the container last started by request (empty when Docker won't say) | |
| `GET /games/:id` | `{status}` of the game's container, null if none | |
| `POST /games/:id` `{env}` | create the container; `env` only short `EMPIRE_*` values → 201 `{id}` | 422 |
| `POST /games/:id/start`, `/stop` | start, stop → 204 | 404 no container |
| `DELETE /games/:id` | remove the container → 204 | 404 |
| `DELETE /games/:id/volumes` | remove its three named volumes → 204 | |
| `GET /games/:id/logs?since=` | its log as text | 422 bad window |
| `PUT /games/:id/config` `{files, executable}` | write up to five named text files to the config volume → 204 | 422 |
| `GET /games/:id/config/:file`, `/newcap_script` | one file as text | 404 absent |
| `POST /games/:id/world` `{fairland_args}` | `files -f`, then fairland with six whole numbers → 204 | 422 |
| `GET /games/:id/archives`, `/archives/newest` | `{names}` newest first; the newest archive's bytes, named in `x-archive-name`, or 204 | |

Docker's refusal is a 502 carrying Docker's message.

### 7.6 Live updates (Turbo streams)

One stream per country: `EmpireOutputBroadcast.stream_name` =
`empire:<game>:<country name>`, so a page survives a new gateway session.

| Target | Action | When |
|---|---|---|
| `empire-transcript` | append | every payload except `refused` |
| `command-status` | replace | a `refused` payload; cleared by the browser on the next send |
| `tab-alert-feed` | append | a message arrives (a hidden alert, counted by **hidden-tab alerts**) |
| `game-clock` | replace | the turn or next update changes (**game clock**) |
| `warnings-pane` | replace | a new `starvation` read is stored (**warnings pane**) |
| `budget-pane` | replace | a `budget` command is journaled, or the turn advances (**budget pane**) |
| `checklist-pane` | replace | a command is journaled and the checklist isn't dismissed, or the player first scrolls to the sector table (**first-session checklist**) |
| `empire-prompt` | replace | a payload with a prompt |
| `command-btus` | replace | a payload with a command prompt (the BTU count beside Send) |
| `empire-open-question` | append / remove | a question opens / is answered or a new prompt arrives |
| `messages-unread-count` | replace | a message arrives |

### 7.7 What a client may and may not do

- The play page never fetches Empire data except through the routes above; panes reload one at a time, after output lands, never on a timer. The exceptions are a pane whose first load failed, which retries at most `PANE_RETRY_LIMIT` times, and a pane read refused by its rate limit, tried again after its `Retry-After` at most `PANE_REFUSED_LIMIT` times in a row (D-18). A page in a hidden tab reads no panes until it is shown.
- Nothing in a browser receives an Empire password or another country's session data, nor a deity record except through **see history**.
- Command help, autocomplete, route drawing and the route check run without contacting Empire.
- While a game runs, no page shows a player where any country's capital is, except their own through the Nation pane's `xdump` (G-2, `R-115`). Capitals come from fairland's plan, which only the deity knows.
