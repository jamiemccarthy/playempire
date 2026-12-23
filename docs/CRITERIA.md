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
checks a rule carries a comment naming the row, `# R-24`, alone on the line
directly above its `describe`, `context` or `it`. A spec checks exactly one rule; a walkthrough that touches several is an
integration spec and names none. The individual cases live in the specs, not
in this table. `spec/docs/criteria_coverage_spec.rb` fails when the comments and this
table disagree.

---

## R — rules

### Gateway

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-1 | a server greeting and OK replies | **log in** sends `client`, `options utf-8`, `coun` with the name in double quotes, `pass`, `play` in that order; a name holding a double quote is refused before `coun`; a refusal names the step and never the password | automated |
| R-2 | raw server lines | base-36 IDs read; unknown IDs treated as output; shift-out/shift-in decoded into highlighted runs; tabs expanded to 8 columns; other control characters dropped; command-prompt text parsed into minutes and BTUs | automated |
| R-3 | output then a prompt; a flash or inform mid-command | output is posted once, at the prompt, with the prompt described; flash and inform are posted immediately | automated |
| R-136 | a deity session, from its login greeting to its close | nothing is posted to Rails; a player's session with the same output posts all of it | automated |
| R-4 | input lines; `C_REDIR`, `C_PIPE`, `C_EXECUTE` from the server | a newline or control character is refused; `>` or `\|` starting a word outside quotes is refused at a command prompt, and allowed inside a word (`?min>50`) or at a question; redirect and pipe requests are refused with an interrupt; execute is refused for any unregistered path | automated |
| R-5 | a line whose first word is an intercepted command, at or above its minimum abbreviation | answered locally with a sentence saying where the feature went; nothing sent to Empire; the session stays at the command prompt; shorter prefixes are forwarded; each minimum abbreviation is the one `PrefixResolver` computes | automated |
| R-6 | a password-bearing deity `edit c …` | none of its output reaches the handler or a synchronous caller, before or after any question it asks | automated |
| R-7 | trace on | `pass`, `add` and `edit c … r` lines show `<password>`, reading a quoted country name as one argument; answers to a silenced command's questions are withheld and marked | automated |
| R-8 | two callers on one session | one line in flight; a second caller waits up to `wait_timeout`; **run** waits for a command prompt and gets 423 at once if a question is open; a reply never reaches a caller it doesn't belong to | automated |
| R-9 | an open for a (game, country) already held | the existing session is returned, including to an open that arrives while the first is still logging in; a closed session is forgotten; sessions are keyed per game, and opens for different countries don't wait on each other | automated |
| R-10 | sessions idle at a command prompt | **keepalive** sends `version` silently to each, and to none that are busy | automated |
| R-11 | requests to the gateway API | no or wrong secret → 401; unknown session 404, refused input 422, bad login 502, timeout 504, open question 423, sanctuary 409, bad JSON 400; deity endpoints 403 for a non-deity session | automated |
| R-12 | a game name | the gateway asks Rails for its endpoint once, caches it, and asks again after a failed connect | automated |
| R-13 | an internal request | without the shared secret → 401; rack-attack exempts `/internal/` only when the secret is present | automated |
| R-14 | captured `xdump` output | records parsed (including `\040` and `\134` escapes); the table layout is fetched, never hard-coded; symbol tables and bitsets decode to names; `-1` decodes to nil; deity and player record shapes are both read; `passwd` is absent from every decoded record | automated |
| R-15 | captured `map` / `bmap` grids | cells read with x from the header (sign worked out from a dash or zero column, else from direction) and y from the row label; highlighted cells marked; blanks omitted | automated |
| R-16 | owned, sighted and remembered inputs for the same sector | the composite takes owned over sighted over remembered, and invents or drops no sector | automated |
| R-17 | a sanctuary country asks for its map or nation | refused before `map` or `bmap` is sent; 409; the play page's map or nation pane says it appears once the country leaves sanctuary (`break`), and the standalone page sends the player back to play with the instruction to `break`; more than the map/nation limit per minute is refused | automated |
| R-18 | a country with no units of a kind; a unit whose type the country's tech can't see | **nation view** skips that kind's `-chr` read; unit types are joined to names for the kinds it has; a unit with no `-chr` row is still listed, as "unknown type N", and counted military | automated |
| R-81 | a line sent with the prompt it was checked against | written only at that prompt (the same kind, and for a question the same question); refused unsent, with a note to send it again, when the server has moved on | automated |
| R-71 | two callers needing one game's deity session | the second waits for the first to close it and release the lock, or gives up after its wait; neither can close the other's session; a holder that never releases blocks only until its hold runs out | automated |

### Games

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-19 | a set of game options | invalid options, an odd world width or height among them, raise with every problem named; the container environment, econfig and `Game` attributes carry the same world size, ETUs per update, BLITZ and whether the game uses food (NOFOOD); `max_btus` reaches all three; the schedule and `Game` carry the same `update_minutes` | automated |
| R-20 | options with and without `starts_at` / `ends_at`, and a creation-time anchor | **render schedule** produces the three shapes, a game with no `starts_at` counting from its creation minute; times in `YYYY-MM-DD HH:MM` UTC; Empire's own parser (`empsched`) reads each as intended, and an anchored schedule keeps the same update times whenever it is read | automated |
| R-21 | create-game options | the request writes a `pending` row and queues provisioning with the options; a duplicate name refused with an error the form shows, including one created between the check and the insert; provisioning writes the config files, builds the world with `files` and `fairland` only when the data volume has no `newcap_script`, creates a labeled container once, runs again until "Listening on", then queues setup | automated |
| R-140 | the ship types file and the manual | `config/empire/ship_types` defines every ship type Empire's `ship.config` does, in every detail, except the one D-84 leaves out; neither it nor any manual page names that one | automated |
| R-107 | a game created with a past `starts_at`; a local `starts_at` / `ends_at` with a browser zone name | a start more than `GameOptions::PAST_START_LIMIT` in the past is refused with a message saying to pick a later time or leave it blank, and no game is created; a start within that limit, or now, is stored blank, so the game starts once set up; a future start is kept; options rebuilt by `GameOptions.restore` keep the stored start; a local time is stored as the UTC instant that zone has on that date, including either side of a daylight-saving change; a missing or unknown zone is refused; the form keeps what was typed | automated |
| R-108 | the new-game form in a browser | each time field's label names the browser's IANA zone; focusing an empty end field fills it with the current local time rounded up to the next 10 minutes; a field already holding a value keeps it; a fill left unchanged is cleared when focus leaves, so an untouched end field still submits blank | automated |
| R-113 | a time on any page, player or admin | rendered as a `<time>` the browser rewrites into the viewer's zone, with UTC as the text without JavaScript (a time of day alone when asked for); the admin game page adds Rails' relative phrase; no view formats a time itself | automated |
| R-76 | creating a game | provisioning reads `newcap_script` from the game's data volume and stores its capitals once as `planned_capitals`, refusing a count other than `num_countries`; setup reads them from there | automated |
| R-74 | create game in production | config files reach the game's named config volume through a short-lived container; nothing is bind-mounted from the host; the container joins `EMPIRE_CONTAINER_NETWORK` when it is set and publishes a localhost port otherwise | automated |
| R-22 | container manager calls | create uses only the fixed template (image, mounts, limits, label); list parses status to `running`, `restarting` or `exited`; missing container → `NotFound` | automated |
| R-23 | a booted world | **set up game** stores the deity password before sending it; creates each missing country with `add` and `newcap`; a question mid-command raises `Interrupted` with the password redacted; logs in as every country; goes `running`, or stays `pending` with start and reminder jobs scheduled; a second run refuses | automated |
| R-24 | country attributes | name ≤ `Country::NAME_LENGTH`, ASCII letters and digits with single spaces between words, starting with a letter, stray spaces squished, unique in the game, not `POGO` in any case; number in `Country::NUMBERS`; one country per user per game; password generated on create | automated |
| R-25 | a claim | the lowest unclaimed country is taken with `SKIP LOCKED`; the name is checked locally, then renamed on the server, then logged in under; only then is the row written; Empire's refusal text becomes the reason; nothing is written on failure | automated |
| R-26 | a rename request | refused with the flag off; once per country; same server-first order | automated |
| R-27 | reservations | name rules as R-24 and unique against countries and active reservations; one active per user per game; only a pending game; refused when full; cancel stamps `cancelled_at` | automated |
| R-28 | a pending game with reservations | **remind** mails each active, unreminded reservation once before `starts_at`, and none after | automated |
| R-29 | `starts_at` reached | **start game** claims a country for each active reservation, skips failures, sets `running`; does nothing for a game that isn't pending or isn't due | automated |
| R-137 | running games before, at and after their next update | the every-minute **refresh status** run reads only a game whose `next_update_at` has come or whose turn or next update is unknown; the hourly run reads them all | automated |
| R-30 | deity `xdump game` and `xdump updates` output | **refresh status** writes `turn` and `next_update_at`, and `last_update_at` when the turn advances; skips games that aren't running | automated |
| R-31 | a running game with an ending rule | `scheduled` finishes after `ends_at` and not before; `last_standing` finishes when at most one country holds sectors, never for a one-country game, reading the decoded tables; the standings recorded are each country in play with its sectors, civilians, military, money, tech, research, education, happiness, ships, planes, land units and nukes, most sectors first, taken from the latest saved snapshot when the world can't be read, and carry no password; a last-country-standing reason names the country; `admin_declared` is never finished by the evaluator | automated |
| R-32 | `finish!` | sets status, time, reason and standings together; raises if already finished, queuing nothing; queues stopping the container, which is retried while Docker refuses; queues one finished mail per country a player claimed | automated |
| R-135 | the finished mail | names the game, the reason and the final turn, the recipient's place, and every country's final-standings stats with its player's display name where there is one; a dash for a stat the standings lack; says when there are no stats; links the finished page; never an email address | automated |
| R-33 | labeled containers and game rows | **reconcile** reports orphaned containers, missing containers and status mismatches, and changes nothing; it runs on a schedule | automated |
| R-70 | a player wanting a country | countries are taken only by reserving before the start; `/claim` is refused for running, pending and finished games | retired |
| R-114 | a signed-in player with no country in a running game | the games list and game page offer a join form while the game is set up, has a free country and no country has left sanctuary; joining claims a free country under the typed name and opens the play page; once a country has left sanctuary, or none is free, or the game isn't running, nothing is claimed and the player is told why; a name the claim rejects is reported | automated |
| R-115 | a running game's page | lists the countries with no capital locations | automated |
| R-116 | a signed-in player on the account page | sets a display name once (spaces squished; length checked; ASCII letters and digits with single spaces between words, starting with a letter; unique ignoring case; reserved names refused, and any word that begins with one on either moderation list); a second try is refused with "ask an admin"; a user whose name a list later catches still saves; the page shows games started, finished and won, a tie at the top winning nothing | automated |
| R-117 | the forum | names each author by display name and never by email address; a player with no display name is sent to set one before starting a thread or replying | automated |
| R-123 | an admin on the players page | lists every player; changes or clears any player's display name with the account page's checks; a non-admin gets 404 and changes nothing | automated |
| R-118 | a game's page | while the game runs, names no player, only countries; once finished, the standings show each claimed country with its player's display name, and nothing for a country with no player or a player with none; never an email address | automated |
| R-72 | a running game, with or without an ending rule | evaluated every minute without anyone asking, its world read at most once per turn | automated |
| R-73 | admin stop and start | stop sets `stopped`; start returns to the previous status, queueing the start job for a pending game whose start went by; a finished game stays finished | automated |
| R-77 | an admin ending a game | finished with a reason, recorded with the admin's identity | automated |
| R-141 | a player's choices for a new game | each number outside `PlayerGameCreation::BOUNDS` is refused with its range; a world with one side more than `MAX_SIDE_RATIO` times the other is refused; more sectors per country than `WorldLand#largest_per_country` is refused with the most that fit; a blank start, or one in the last hour, is refused, as is one sooner than `EARLIEST_START` less `START_CLOCK_SLACK` or more than `LATEST_START` away; nothing is created | automated |
| R-142 | a player creating a game | refused once the games they created that are pending or running reach their `max_pending_or_running_games`; stopped and finished games and other players' games don't count; raising the column allows more | automated |
| R-143 | a player creating a game when `Game::MAX_PENDING_OR_RUNNING_GAMES` games are pending or running | refused with "The server is full right now" | automated |
| R-144 | a player who created `Game::PLAYER_CREATIONS_PER_DAY` games in 24 hours, ended or not | refused until one is older than 24 hours | automated |
| R-145 | a new game's name | refused when its length is outside `Game::NAME_LENGTH`; when it is in `Game::RESERVED_NAMES` once hyphens and digits are removed (`sys-admin`, `admin2`), though a name merely containing one (`winter-empire`) is accepted; or when any part of it begins with a word on either moderation list, whatever follows (`badword2`); an existing game whose name a list later masks still saves | automated |
| R-146 | the creator of a pending or running game ending it | finished with their reason or the default, recorded with their identity; a reason either moderation list masks is refused and the game left as it was; a pending game with no standings and no world read; their slot is freed; another player and an admin who isn't the creator get 404 and change nothing; a finished game is refused | automated |
| R-147 | the creator of a game, not an admin | gets 404 from the admin game page, nations, schedule and finish, and can't read their running game's history | automated |
| R-148 | an admin creating a game | recorded as its creator; none of a player's bounds or caps apply | automated |
| R-149 | a pending game ended before it is ready | provisioning builds nothing, or stops a container it already created instead of starting it; setup doesn't begin, or leaves the game finished and not set up; no starting-soon reminder is mailed | automated |
| R-150 | the new-game form's start field in a browser | loads holding the local time `GameOptions::DEFAULT_START_AHEAD` from now rounded up to `DEFAULT_START_ROUNDING`; below it says how far off the time is, rounded down, in minutes up to two hours, hours under 72 and days after, or how long ago; on the player's form a time sooner than `PlayerGameCreation::EARLIEST_START` or later than `LATEST_START` is invalid, says why, and doesn't submit; on the admin's form a past time or a blank one is accepted | automated |
| R-151 | a game starting with reservations | each player with an active reservation is mailed once that it started, naming their country and linking to its play page, or, when their country couldn't be set up, saying they can still join and linking to the game's page; a cancelled reservation gets nothing; a retry, or a game not yet due, mails no one | automated |
| R-152 | the land chosen on a new-game form | the home island gets the sectors the small islands don't take, and fewer than `GameOptions::MIN_SECTORS_PER_COUNTRY` is refused; in a browser, the text below the choices gives the share of the world that is land, whether countries are cramped, small or large, and how much sea lies between them, and changes with the world size and countries too; the most land it allows equals `WorldLand#largest_per_country`; on the player's form more land than that, or one side more than twice the other, is invalid and doesn't submit; on the admin's form it only warns; the game's page shows the sectors chosen | automated |
| R-153 | the sliders on a new-game form in a browser | the form loads with the default countries at the size recommended for them, or after a refusal with the size submitted; moving the countries slider, or typing a number, sets the size recommended for that many, which grows with the countries and the land each gets, is always one a player may create, and leaves open sea at the default land; a size changed afterward stays, with the recommended one named in the text, until the countries change; changing the sectors per country leaves the size alone, and changing the countries leaves the sectors alone; each slider and its number box follow each other, and the sectors box takes numbers past its slider's end | automated |
| R-154 | a name typed on a new-game form | `GET games/name_check` gives a signed-in user the first reason `Game` would refuse the name (characters, length, reserved, a listed word, taken), or none; in a browser that reason, or that the name is available, appears under the field once typing pauses, a name with a problem doesn't submit, a name still too short is let be until the field is left, and the form doesn't move as the message appears | automated |
| R-155 | a pending game ended with reservations | each player with an active reservation is mailed once that the game won't be played, with the reason, the country they had reserved and a link to the games list, and no email address; a cancelled reservation gets nothing; a game that had started sends none | automated |
| R-156 | the rules of the game behind the homepage, in one game from a fixed seed on the smallest map | 3 or 4 countries, each with room for a home; they break sanctuary, explore, designate, launch ships and land on each other, in that order, and it is over within two minutes; battles light hexes red, no hex twice within a second; the same seed gives the same game again and another seed a different map | automated |
| R-157 | the game behind the homepage, in a browser | plays by itself with no requests to the server, hidden from screen readers and ignoring the pointer; when a game ends, brightens the winner's land, then fades out and starts another on a new map; stops while the tab is hidden and carries on from there; opens on a quick game ten seconds in, later games starting from the beginning; with reduced motion preferred, one still map from partway through a game | automated |
| R-158 | treaties in the game behind the homepage, in one game from a fixed seed | two countries sign one, and neither fights the other until one of them breaks it; a notice is posted of each one signed or broken | automated |
| R-159 | what the game behind the homepage says, in a browser | the notice of a treaty signed or broken stays up, apart from the news, until the game changes it, and shows on a phone, above the title; of the news, the most important headline waiting is next, major ones each getting a turn, and one fades after 5 seconds if nothing follows; the place it is about is marked; a nuclear strike shows at once with a much larger marker, on a phone too, where other news is left out | automated |
| R-160 | planes in the game behind the homepage, in one game from a fixed seed | they take off and then bomb rivals, moving a hex a step; each is drawn pointing the way it is going | automated |

### Output, play and history

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-122 | pane reads while every read slot is taken | each pane answers at once without asking the gateway, keeping what it shows; play input still goes through; a slot is given back after every read, including one that fails | automated |
| R-134 | a pane refresh past its per-country rate limit; a play page in a hidden tab; output ending in a question | the refusal answers 429 with `Retry-After` (a full page gets the controller's own answer), and the page reads that pane again after the wait, replacing what it showed; a hidden page sends no pane reads and refreshes once when shown; the prompt is broadcast before the output | automated |
| R-34 | an output payload | unknown kinds, and the app's own turn and hint kinds, refused (422); appended to the transcript; prompt replaced; the BTU count beside Send replaced at a command prompt and kept at a question; open-question line added at a question and removed at the answer or next prompt; a flash or inform to a player who paused alerts still appears, unmarked as an alert | automated |
| R-35 | payloads for a country | **scrollback** gets the plain text of each; a sweep moves `recent` into the gzipped archive past `Scrollback::SWEEP_THRESHOLD` and leaves smaller rows alone | automated |
| R-138 | output broadcast while a page's websocket is dead, or lost with no reconnect; a question asked or answered meanwhile; a broadcast of something already fetched | **missed output**: the transcript has every line once, in order, with the words a reload shows; the prompt, BTU count, Send or Answer button and open question match what Empire is waiting for; a reconnect that missed nothing changes nothing on the page; no session is opened; only the player's own country's text | automated |
| R-139 | a pane's broadcast sent while a page's websocket is dead; a newer one arriving during the fetch; a reconnect that missed none | **missed output**: the game clock, warnings, budget, checklist, unread count and command help's standing each become what a reload shows, from the player's own country's stored rows, with nothing asked of Empire; the newer broadcast stays; a pane that hasn't changed isn't replaced | automated |
| R-36 | a batch with the sanctuary-break line | `broke_sanctuary_at` stamped once; other output ignored | automated |
| R-37 | commands sent on a player's live session | each forwarded or intercepted command journaled once with a password-free line and its output; silenced commands, keepalives and answers to questions are not; a repeated key is a no-op; `turn` stamped from the game; numbering continues after the highest sequence Rails holds for the country, which Rails sends when it opens the session, so a restarted gateway's commands are still stored | automated |
| R-38 | play input | empty line ignored unless a question is open; `name` with a forbidden word refused; command echoed, or an answer shown on its question's line; strict and relaxed limits per country and command, and one listing limit shared by the free maps and listings, only at a command prompt | automated |
| R-39 | typed command words | `EmpireCommandLimit.for` matches each limited command by prefix from the minimum abbreviation `PrefixResolver` computes, and nothing shorter | automated |
| R-40 | snapshots across turns | first and every `FULL_INTERVAL`th are full, the rest deltas; reconstruct(turn) equals the captured world at that turn; no `passwd` stored; one per (game, turn); the capture job runs once per update | automated |
| R-41 | snapshots and journal | **read world at a time** returns the last snapshot at or before the time and the commands after it; at a turn, that turn's commands | automated |
| R-42 | a viewer and a game | snapshots, timeline, slices and forum embeds are visible when finished or to an admin; otherwise 404 or literal text | automated |

### Communication

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-43 | a message of each kind | reaches exactly its audience (allies read from relations); blocked pairs dropped silently; nothing stored when nobody is left; deliveries fixed at send | automated |
| R-44 | a delivered message | each recipient except the sender gets a new unread count, and a hidden-tab alert (outside the transcript) unless they paused alerts | automated |
| R-45 | blocks | either direction blocks both ways; no self-block; global across games | automated |
| R-46 | a report | body and author copied at report time; survives the original being deleted | automated |
| R-47 | text and word lists | replaceable words masked only when the reader's switch is on; serious always; masks keep length; a listed word inside or at the start of a longer word isn't masked; stored text unchanged; serious words recorded once per distinct word | automated |
| R-48 | a `name` command, or the answer to its `Name?` question | refused when any word of the name begins with one on either moderation list, whatever follows; `~` allowed; other commands and other questions untouched | automated |
| R-49 | the forum | read signed out, post signed in; Markdown sanitized; blocks, masking and serious matches apply as for messages | automated |
| R-80 | forum writes | a player past the thread or reply limit is refused and nothing is stored, while other players can still post; one address past the `forum/ip` throttle is refused across accounts | automated |
| R-50 | game reference tokens | well-formed tokens parsed; unresolvable or invisible ones left as literal text, never an error | automated |
| R-51 | a slice request | one row per key; rendered once in a job; a missing turn draws a blank frame; served only under R-42 | automated |

### Backups

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-52 | container logs after an update was due | no `empire-backup` line, or a `failed` one, raises an alert, as do the game-containers service or Docker being unreachable and a running game with no container; a fresh `ok` doesn't | automated |
| R-53 | a newest archive | uploaded once to `backups/<game.id>/`, stamping `backup_uploaded_at`; older objects pruned to the keep count; an archive that can't be read or an upload R2 refuses is logged and reported to Sentry, and stamps nothing; the newest can be downloaded to a file only its owner can read | automated |
| R-54 | an update | the hook writes an archive, prints `empire-backup ok`, and the update completes even when archiving fails | manual — after an update, the container log shows `empire-backup ok` and the turn advanced |

### Site and admin

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-55 | requests while the launch flag is off, and to `/admin` | non-admins: `/` is the coming-soon page and other paths 404; admins and development pass; `/admin/*` and `/admin/jobs` 404 for non-admins | automated |
| R-56 | admin game actions | create renders errors on bad options; whether the game uses food reaches the game row and the container's econfig and environment, each way; start and stop drive the container; destroy needs the typed name, deletes the row and its history (keeping reports), then jobs remove the container and its volumes, and its archives in R2; nations shows no `passwd`; schedule edit writes, keeps `update_minutes` in step, then reloads and, on the same deity session, writes a running game's next update and replaces every country's game clock, or clears the next update when it can't be read | automated |
| R-68 | the games list and a game page | pending (set up), running and finished games listed; a finished game's page readable signed out, others redirect to sign in | automated |
| R-82 | the admin dashboard | lists anomalies first, each linked to its game or labeled as the site's: the game-containers service unreachable, Docker not answering it, or the gateway unreachable, each check bounded in time; a container whose game no longer exists, a game whose container is gone, or one whose container's state doesn't match its status; a game whose deity lock expired without being released; a running game whose update is overdue or that hasn't updated for several intervals; a running game with no backup in R2 for several intervals; a game container Docker is restarting after crashes, or restarted within a set window, with its restart count, from the same one listing; says so when there are none | automated |
| R-83 | the admin dashboard | lists users with a session used in the last week, most recent first, with that time and their countries; leaves out anyone idle longer | automated |
| R-84 | the admin dashboard | each listed game shows who plays it and who is signed up without a country; the page's query count doesn't grow with the number of games | automated |
| R-124 | the reconciler's container listing | each game container whose Docker restart count changed since the last look is recorded with the count and how many restarts are new; a lower count starts over; nothing for a count unchanged, zero from the start, or a container with no game | automated |
| R-161 | the reconciler's container listing | the image each game's container was created from is recorded on the game, and kept when Docker doesn't give one | automated |
| R-162 | a game's config files | what is written to the config volume is stored too, file by file, and only once the volume has it; the container check copies the files of a game with none stored, without replacing a newer copy, and one unreadable game doesn't stop the rest; the stored files can be written back to the volume | automated |
| R-163 | a running game no player gives a command in | its creator is warned once at `IDLE_WARNING_AFTER`, and it finishes at `IDLE_END_AFTER`, under any ending rule, with the reason; a command from anyone starts both over; a game found idle for longer still gets the full notice first; one its schedule ends within the notice isn't warned; a creator who holds a country gets only the finished mail; with no creator recorded it ends with nobody mailed | automated |
| R-164 | the mails about an idle game | the warning names the game, since when it has been idle, when it ends, and that one command keeps it going; the second says it ended and why; both go to the creator and link the game | automated |
| R-165 | a destroyed game's archives | every object under `backups/<game.id>/` is deleted from R2; retried when R2 refuses or leaves some; refused for a game that still exists | automated |
| R-166 | a game's hours of play | updates run at closing time and at each interval back from it, never at opening time, at the same UTC times every day, and Empire's own parser (`empsched`) reads them so; hours that aren't 0 to 23, an interval longer than the hours and a start outside them are refused; a game open around the clock stores no hours; the interval can be read back from the schedule | automated |
| R-167 | a game outside its hours of play | every line is refused, a free command and an answer included, with the time it opens; no route preview runs and the country can't be renamed; the play page still opens with its scrollback and its panes are read; the hours show on the game's page, the games list and the play page | automated |
| R-168 | the new-game form's hours slider in a browser | it loads at midnight to midnight on a bar from noon to noon to noon; the handles stay 1 to 24 hours apart, one pulling the other along; it submits whole hours UTC, the same for either way of drawing the same hours; in a zone half an hour off UTC the bar shifts by that much; an interval longer than the hours, or a start outside them, isn't submitted; a form that comes back with an error shows the hours chosen | automated |
| R-169 | an open play page as its game closes and opens | at closing time the Send button is disabled and a line says when the game opens, in the viewer's zone, and Enter sends nothing; at opening time both are undone, with no reload | automated |
| R-125 | the weekly admin summary | once a week each admin, and no one else, is mailed the same week: new container restarts per game, the games created, started and finished in it, and the dashboard's findings when sent, with "(none)" where there is nothing | automated |

### Help

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-57 | the command table | 183 commands with form, cost and permit bits, generated from the pinned source | automated |
| R-58 | a typed prefix and a country's state | resolves as `comtch` does against only the commands that country can see; `x` → `xdump`; deity commands invisible to players | automated |
| R-59 | every command form | parses into ordered arguments with optional and repeatable flags; every placeholder has a glossary entry | automated |
| R-60 | the help endpoint | never contacts Empire; `info`/`help <topic>` returns that manual page; otherwise arguments with the next one marked | automated |
| R-61 | typed argument words | split as the server splits them, a double-quoted name being one word; each checked by the server's own rule for its kind and command, so a negative number passes only where the command reads one; a word still being typed checked only as a prefix; unknown kinds unchecked | automated |
| R-126 | a country name typed in the wrong case, in a country argument or as the answer to a question asking for one | sent and echoed as the game spells it, in quotes if it has a space, and the start of one name as the whole name; the rest of the line unchanged; a word Empire already takes, a number, a sector, a list, a choice's own word, a non-country argument, a command the country can't use, or a word matching two countries goes as typed | automated |
| R-62 | the prompt catalog | every sample translates or names why not; the catalog matches the C source when the checkout is present | automated |
| R-63 | the manual | every `.t` page parses with no unhandled marker; every see-also and inline link resolves to a page or subject page | automated |
| R-119 | the manual's front page and subject pages | Sector-types and Syntax are linked at the top and not in Concepts (a search still lists them there), followed by Introductions, Subjects, Concepts and Commands in that order; the Expert checkbox is unticked at first, and unticked leaves out every Expert page (Kill among them) and the Server chapter, and a search says how many matches that leaves out, with a button that ticks it; ticked shows them; the browser keeps the choice | automated |
| R-120 | Empire's new-telegram notice and "Messages pane" in the transcript | each wording of the notice is a button that puts `read` in the command field without sending it; "Messages pane" opens the Messages modal; coordinates on the same line stay linked | automated |
| R-64 | a route string from an origin, with and without the world's size | the Ruby and JavaScript walks land on the same sectors; `h` stops, `v` and `m` are skipped; given the world's size, each step wraps around its edge into the range Empire prints | automated |
| R-65 | typing and clicking on the play page | coordinates highlight; direction letters in the path argument draw a route from the last coordinate, and in any other argument draw none; a route across the world's edge is drawn leaving one side of the map and coming in on the other, never across it, with the arrowhead on its last sector; a click fills a sector argument only, including one offered among alternatives or named with a role, and adds to rather than replaces a sector typed for an earlier argument; the pointer is a crosshair while a click would fill the command and a pointing hand while it would select | automated |
| R-66 | a typed move route | the first step the server would refuse is marked; the mobility estimate matches the server's charge for the same sectors | manual — compare against the server's answer for the same move in a development game |
| R-67 | Tab in the command field | completes the first word only from the commands this country can see; focus stays in the field whether or not anything completes | automated |

### Invariants

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-78 | every path a password could take | no Empire password appears in an output payload, broadcast, scrollback, journal row, trace, log line, snapshot or decoded record | automated |
| R-79 | player-facing controllers | read only through the player's own session; deity endpoints refuse non-deity sessions | automated |
| R-87 | every container the game-containers service runs | game containers, the helpers that write and read volume files, and the archive reader all carry `SECURITY_OPTIONS` (no capabilities, no new privileges, read-only filesystem, a process limit, no core dumps); the pinned image's user is not root | automated |
| R-89 | Docker access | only the `game-containers` role mounts the Docker socket and no role has `DOCKER_HOST`; only `web` and `game-containers` hold `GAME_CONTAINERS_SECRET`; the service answers only its health check without the secret, and only routes that name a game by id; it refuses an environment other than short `EMPIRE_*` values, config other than a few named text files, fairland arguments other than four whole numbers, and bodies over its limit; nothing it returns carries a container's environment | automated |
| R-88 | the pinned game image | its only programs are `/bin/sh` and Empire's `emp_server`, `files`, `fairland`, `empsched`, `pconfig` and `empire-backup`; its `/bin/sh` refuses any command but the backup, printing nothing on standard output | automated |
| R-85 | the production network layout | game containers join `EMPIRE_CONTAINER_NETWORK`, which is not `kamal`; the gateway role joins it as a second network; no other role or accessory joins it; the pre-app-boot hook creates it as an internal network with no host address on its bridge | automated |
| R-105 | every command the app sends without the player typing it (pane reads, keepalive, play-page aids) | each costs no BTUs in the command table | automated |
| R-86 | the game images in production | the pre-app-boot hook pulls `GameContainers::Docker::PRODUCTION_IMAGE` and `PRODUCTION_TOOLS_IMAGE` onto each host before anything boots | automated |

### Play-page aids

| ID | Given | Expect | Instrument |
|---|---|---|---|
| R-75 | a clicked destination | the route comes from Empire's `bestpath` on the player's own session; an `explore` one step from its starting sector gets that step and `h` with no `bestpath`, owned or not; a further `explore` asks one `bestpath` to the destination and its neighbors and gets the destination's own route, or the cheapest owned neighbor's plus the step into it; with neither the line stays as typed and the status line says why | automated |
| R-90 | a running game's play page | the clock pane shows `games.turn`, a countdown to `next_update_at` and the update frequency without contacting Empire; it is replaced on every country stream when the turn changes | automated |
| R-91 | the turn changing | a divider naming the new turn is appended to every country's transcript | retired |
| R-92 | up and down arrows in the command field | step through only this player's earlier command lines in this game, not their answers to questions; down past the newest restores the line being typed | automated |
| R-93 | a coordinate in Empire's output | renders as a link; a click scrolls the map to the sector and does what a click on that map cell does; a range is not linked; output text is escaped before any link is added | automated |
| R-94 | a message, flash or inform arriving while the page is hidden | the tab title counts them and clears when the page is visible; a browser notification only if the player turned them on; a new message from the app's own messaging counts the same way, through an alert that is not a transcript line | automated |
| R-95 | a click on a sector, when it is not filling a sector argument into the command | the cell is boxed in the panel's dotted line, keeping any layer fill; a second click on it clears the selection; the always-present panel beside the map shows an owned sector (its designation with any change waiting for the next update, and the designation's name under it inside the column, its figures under short labels, two label/value pairs to a row, unfree workers always, food and in-ground fert only in a game with food, in-ground ore, gold, crude and uran under the sector table's labels; the cell's hover shows the same figures under the same labels in the same order), with no scrolling either way even when the sector holds every item; its one button, Designate, fills the command field without sending; a click that fills a sector into the command leaves the panel as it was; a sector in sight but not owned shows only its coordinates and "In sight", one out of sight only its coordinates; any sector with the player's units lists them under the rest, ships by fleet, planes by wing and land units by army, then each kind's in none, each with its number, type, name, efficiency, mobility and tech; a ship with its own speed, firing range and guns as `sstat` prints them and cargo against what its type can carry; a plane with its range, hardening, flags and any nuke; a land unit with its fortification, retreat percentage and cargo; notes for the units aboard (a ship's against what it holds), stopped, mission and retreat; a plane or land unit aboard another unit listed only under its carrier; the units scrolling with the rest of the panel, not in a box of their own; each group folding away under its heading's triangle and staying folded when the panel is redrawn; with nothing selected the panel is blank and keeps its size; its bottom edge stays inside the map pane; a click between two sectors (x + y odd) selects nothing, fills nothing and shows no tooltip | automated |
| R-96 | each map layer button but Distribution | colors each owned sector from the map pane's own data, with exactly one button pressed (None at first); no Food button in a game that doesn't use food; no Empire call | automated |
| R-97 | the player's units, military and economic types, at 100% efficiency and below | each kind is drawn once per sector at its location from the player's own `xdump` data, red if any unit there is a military type by its type's flags and firing range, else blue, hollow if any is below 100% efficiency, else solid, with a dark edge and a minimum size; its label says which; a sector's ships, planes and land units are listed in the sector's own hover, which wraps and stays on screen, and each kind's in its marker's label, by fleet, wing or army then those in none, named ships then counted types with plurals that read as English, leaving out a unit aboard another, and no marker has a hover of its own; the Nation pane's rows link to them | automated |
| R-98 | zoom and "Show capital"; scrolling the map pane | change only the view; no Empire call; the controls row stays in view as the map and sector table scroll, its zoom buttons the layer buttons' size | automated |
| R-99 | the sector table | lists only the player's own sectors, from their own `xdump sect`, in columns ordered as the sector panel lists its figures, with Food and Fert only in a game with food; sorting contacts nothing; a click on a sector's coordinates selects it on the map without scrolling the pane | automated |
| R-100 | the warnings pane | after an update, in a game that uses food, `starvation` runs on the player's own session within the per-country read limit, and never in one that doesn't; the report shows, with its turn, only when it names something that will starve, and the pane says "(none)" otherwise; the budget never shows here | automated |
| R-121 | the budget pane | shows the player's own latest `budget` output, however abbreviated, as rows of expenses, income and treasury with amounts grouped by thousands, and with its turn when known; output in any other shape as printed; before that, says it is unknown and offers the command; once the budget is `Command::BUDGET_RELOAD_TURNS` turns old or its turn unknown, a Reload (1 BTU) button under the turn only fills in the command, and is dimmed while the command field holds anything; refreshes when they type it and when the turn advances, and not for other commands | automated |
| R-101 | the news and relations pane | reads only the player's own `xdump news` and `xdump relat`, never a deity session; each headline's hover title gives when it happened (first and latest for a repeated one), in the viewer's time zone; a name change Empire credits to the deity reads "A country is claimed or renamed" | automated |
| R-102 | a player returning after missed updates | the summary shows only when messages arrived or headlines name their country since, and then gives those, with the turns missed in its heading; with neither it stays hidden, and never says that nothing arrived or that the news is loading | automated |
| R-103 | an open question with a fixed set of answers | each answer shows as a button that fills the answer field without sending | automated |
| R-104 | the first-session checklist | break, explore, designate and budget tick from the player's own `commands` rows; the sector table step ticks only when the player scrolls the map pane to the table's end, and has no button; move ticks only for civilians moved into a sector an earlier `designate` named, by a move Empire carried out; once dismissed it stays dismissed | automated |
| R-106 | a key pressed on the play page, wherever focus was | with no modal open and no other text field focused, a printable character, Backspace or arrow goes into the command field (up and down step command history, left and right move the cursor); with a modal open or another text field focused, it goes there | automated |
| R-109 | the Nation pane in the play-page sidebar, with a very long money or reserve figure and scrollbars that take up room | no value is cut off or runs past the sidebar's edge; a value too long for its row wraps | automated |
| R-110 | the last-login time in the Nation pane | "just now" under a minute; "N minutes ago" under an hour; "N hours ago" through 36 hours; beyond that an AP-style month, day and 24-hour time ("Oct. 21 14:51") in the viewer's browser zone; the exact moment stays in `datetime` and `title` | automated |
| R-127 | the Nation pane's unit tables, for a country with a ship in a fleet and a ship in none, and planes and land units in a wing or army and in none | the ship, plane and land unit tables give each unit's number and its fleet, wing or army letter, with an empty cell for a unit in none; a column heading sorts its table descending, then ascending, contacting nothing; the sort survives the pane's refresh | automated |
| R-128 | the player typing a command line, then `info <topic>` | the pane and the map show the command's help with no request; only the `info` line asks the help endpoint, once | automated |
| R-130 | `navigate` typed with ships as a number, a list, a fleet letter, a sector or something else, and a click on a destination | typed letters draw from the flagship (the first selected ship with a crew that can sail), or from the sector given; a step into land the map shows is marked refused and one into a sector it shows nothing in is not; a click puts the fewest-steps route the map allows, around the world's edge when that is shorter, ending in h, after the ships, replacing a typed path, or the coordinate when none reaches it, and contacts nothing; ships it can't work out draw nothing; a path that meets unseen land is stopped by Empire, which asks for the rest | automated |
| R-131 | a player's sent messages, one addressed to a country that has blocked them | the Sent list shows each, newest first, with "every country", "your allies" or the names it was addressed to, the blocked country among them; others' messages never appear; an empty list says nothing was sent | automated |
| R-132 | a long list of typed lines, from sensible to line noise, in sanctuary and once active | the browser's command help (`command_line_help.js`) and `EmpireCommands::CommandHelp` give the same answer for every line | automated |
| R-133 | a player typing a command word, then a designate or move line, in sanctuary and once active; Empire prompting while a line is typed | the context line is blank, then lists the commands the word could become, then shows the one command's form; blank at a sector or number; lists the designations a player may make in ASCII order, or names the one typed ("j light manufacturing"); commodities match on the first letter; it refills when the prompt block is replaced | automated |
| R-129 | the Distribution layer chosen, for a country with a sector distributing to another along an owned path and one with no path; an owned sector with a distribution center elsewhere and thresholds | the gateway reads `xdump sect` and Empire's `bestpath` from each sector distributing elsewhere to its center, on the player's own session, once per choice, for at most `DistributionView::MAX_ROUTES` sectors, and refuses choices past the per-country limit without asking the gateway; the map draws each route to its center with an arrowhead and a cross on a sector with no route, colors no sector, keeps the routes through a map reload without asking again, and removes them for another layer; the choice is kept across a page load, which asks again; a gateway error gives no routes; the sector's hover and the inspector show its center and each threshold above 0 | automated |
| R-111 | a country still in sanctuary typing a word that is no command for it but would be one after `break` (such as `map`); the same word after `break`; a word no country can use | the command help pane says the word works once the country leaves sanctuary and to type `break`; Empire's `"<word>" is not a legal command` reply is shown as Empire sent it, with no line of the app's own added to the transcript or scrollback; a country that has broken sanctuary, a genuine typo and an ambiguous prefix get no hint; the app asks Empire nothing | automated |
| R-112 | the app or gateway refusing a command (rate limit, forbidden name, `execute`, redirection, gateway error) | the refusal text appears on a status line beside the command field (`role=status`), replaces any earlier refusal, is cleared when the next command is sent, and is never in the transcript or scrollback; the transcript kinds are only Empire's output and the player's own commands and answers (D-61) | automated |

R-69 has not been assigned.

---

## U — readability

| ID | Criterion | Instrument |
|---|---|---|
| U-1 | The play page fits a 390px-wide screen as one stacked column with nothing cut off | manual — load `/games/:name/play` at 390px |
| U-2 | While a question is open, the Send area shows the running command, Empire's question, and its plain-English meaning, and the button reads Answer | automated |
| U-3 | Panes show real data on load, not a stuck "Loading…" | manual — load the play page against a development game |
| U-4 | New UI uses only `--pe-*` tokens and the patterns in `docs/STYLEGUIDE.md` | manual — review against the styleguide |
| U-5 | The text under the new-game form's start field changes as each minute passes, and on the player's form a time that falls under 10 minutes away becomes invalid without anything being typed | automated |

## X — experience

| ID | Criterion | Linked | Instrument |
|---|---|---|---|
| X-1 | A first-time player gets through the `how-to-play-empire` first-session commands using only the page. Fails if they have to leave it in most of five tries | G-5, D-44, D-45 | not yet covered |
| X-2 | During play, output and arriving messages show up without a refresh. Fails if any of ten sampled commands needs a reload | G-4, D-4 | manual — play ten commands in a development game |
| X-3 | Someone who wasn't in a finished game can follow what happened from its page and timeline | G-7, D-36 | not yet covered |

---

## Status (2026-12-22)

**Not yet covered**: X-1, X-3 (no game has finished yet).

**Manual only**: R-54, R-66, U-1, U-3, U-4, X-2.

**Partial coverage**: R-90 — the specs check the clock's markup and its
replacement on a turn change, but nothing runs the countdown in a browser.
R-93 — a click on a link is checked in a browser; Enter on a focused link is
not (it is a native `<button>`, so Enter fires the same click).
R-98 — the specs give the capital `xcap`/`ycap` stubbed values; the field
names are checked against a captured `xdump` header, not a live capital.
R-101 — the masked `xdump relat` fixture is a captured deity dump with one
country's values set to -1 by hand, since capturing a player's needs that
player's password.
