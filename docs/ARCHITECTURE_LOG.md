# Playempire — architecture log

What changed in the design, when, and what it replaced. Newest first. This is
the only design document that describes earlier states; the others describe
the current one.

Entries before 2026-10-17 are reconstructed from the planning documents that
then lived in gitignored `working/` (`PLAN.md`, `MVP_CHECKLIST.md`,
`ROADMAP.md`) and from `git log`. The phase letters (A–AK) were those
documents' names for units of work. They appear here as history only; nothing
current should cite them.

---

### 2026-12-25 — Forum maps and units are cached
A `sector` or `unit` reference rebuilt the game's whole world every time its
post was viewed. Its HTML is now kept in the Rails cache, and so is the answer
that it can't be shown (D-42, R-50).

### 2026-12-25 — The word lists cover everything a player types
They applied to messages, forum posts, a creator's reason for ending a game, and
ship, game and display names. Thread titles and typed commands are now masked
where others see them and have their serious words recorded, and a country name
with a listed word is refused when it is reserved, claimed or renamed (D-41,
R-24, R-47). A forum post used to show serious words to a reader with the mask
off.

### 2026-12-25 — Forum references name their options, take a size, and show finished games only
`[[game:NAME|sector:X,Y@A..B]]` is now `[[game:NAME|sector:X,Y|turn:A..B]]`, for
units and commands too, and a post with the old form shows it as text. `size:N`
sets how much of the map a `sector` shows, where every window reached 5 rows
(D-42, R-50). A game has at most `Slice::MOST_PER_GAME` animations (R-51).
References to a running game used to resolve for admins, whose animations were
served by `GET /games/:name/slices/:id`; that route and `SlicesController` are
gone (D-36, #136). A country's name no longer covers the sector a window is
around, so animations are drawn again when next seen (`Slice::FOLDER`).

### 2026-12-24 — Animations have a queue of their own, and forum posts have limits
`SliceRenderJob` shared three worker threads with every other job, and each view
of a post queued it again. It now has a worker of its own with one thread, and
at most one job per slice (D-42, R-180). A slice covers at most
`Slice::MAX_TURNS` turns, where a range could cover the whole game, and is drawn
in one pass over the snapshots. A post embeds one game reference instead of all
of them (R-50), and posts and titles have a longest length (R-181).

### 2026-12-24 — Game backups have a private bucket of their own
Archives were uploaded to the bucket Active Storage uses (`AWS_BUCKET`), which
is public. They now go to `BACKUP_BUCKET`: `playempire-production-backups`, and
`playempire-development-backups` in development (D-38, R-179, #129).

### 2026-12-24 — The forum's `slice` reference is gone; `sector` takes a range of turns
`[[game:NAME|slice:X,Y@A..B]]` is now `[[game:NAME|sector:X,Y@A..B]]`, and a
post with the old form shows it as text. A range on a `sector` used to be
ignored after its first turn, and one on a `unit` or `command` still parsed. The
animation carries its own caption, counting the turns (D-42, R-51). Its file is
linked at the assets domain with a name Cloudflare caches, where it used to be
reached through two redirects to a signed R2 address. Files drawn before this
are drawn again when next seen (`Slice::FOLDER`).

### 2026-12-24 — New games have mountains, and their creator shapes the land
fairland was given four numbers and left to its defaults for the rest, so no
game had mountains, every coast was 10% jagged and each country had two small
islands of about two sectors. All of these are now chosen on the new-game forms
(D-95, R-178), with 10% mountains by default. `POST /games/:id/world` takes six
numbers instead of four. The most land a world is allowed fell by 4 sectors per
country at the default islands, because each small island now counts as at least
`WorldLand::ISLAND_ROOM`.

### 2026-12-24 — A finished game's map shows the whole world, and its replay plays
The final map and the timeline drew a square grid with a dot for each owned
sector and nothing for the rest. They are now a hex map of every sector (D-94,
R-176), bright where a country's land is efficient and full, and the replay plays in the browser from one JSON document (R-177),
where each turn used to be a request for a page. Forum embeds and slices use
the same picture, and their window grew from three sectors each way
(`SECTOR_RADIUS`). `empire_files:generate` also makes the sector types.

### 2026-12-23 — What comes from Empire's source is no longer committed
The command table, the manual pages, the ship types and the questions Empire
asks were generated or copied from Empire's source and committed. They are now
made at setup, in CI and in the Docker build by one task,
`empire_files:generate`, from the empserver-docker commit the games run (D-2,
R-174). It replaces `manual:generate` and `bin/empire-prompts sync`.
`prompt_catalog.yml` became `prompt_examples.yml`, which holds only what was
written here. A ship's speed, range and guns were worked out in `ShipFigures`
from Empire's formulas; the gateway now reads them from `sstat`.

### 2026-12-23 — The play page stops estimating mobility
The map worked out what a typed `move`, `test` or `explore` would cost, in
JavaScript adapted from Empire's move code, and marked the step the starting
sector couldn't afford. That code is gone (D-2, D-48); #120 would ask Empire
instead.

### 2026-12-23 — Manual pages carry their license
The manual's pages named neither their authors nor their license, and the
credits page didn't say that the website isn't under Empire's. Both now do
(R-172, R-173), and the license is served at `/gpl-3.0.txt`. D-2 called the
manual the only content here that came from Empire; it now lists the rest.

### 2026-12-22 — The site credits Empire's authors
Nothing on the site but the manual's own History page said who made Empire. A
credits page now does, linked from a footer and the manual's front page (D-93,
R-172).

### 2026-12-22 — The play page's panes collapse
The sidebar, map and sector inspector were always shown. Each can now be
collapsed to a bar (D-92, R-171).

### 2026-12-22 — A game can close for part of the day
Every game ran around the clock, and players could give commands at any hour.
A creator can now choose hours of play: no updates and no commands outside
them (D-91, R-166 to R-169; closes #119).

### 2026-12-22 — New games update every 2 hours by default
`GameOptions::DEFAULTS` had updates every 10 minutes; it now has 120. Games that
already exist keep their own schedule.

### 2026-12-22 — Destroying a game deletes its backups
Destroying a game left its archives in R2. `GameBackupRemovalJob` deletes them
(D-55, R-165).

### 2026-12-22 — A game nobody plays ends
An abandoned game ran until someone ended it, holding its creator's slot and
a container. `GameEnder` now warns the creator after 7 days without a command
and ends the game after 10, and `GameEvaluationJob` runs it for games with no
ending rule too (D-90, R-72, R-163, R-164; closes #111).

### 2026-12-22 — A game can be rebuilt on a new VM
A game's config files existed only on its volume, so losing the VM lost them.
`game_configs` now keeps copies, `R2BackupUploader#download_newest` fetches an
archive, and the restore runbook has the steps (D-89, R-162; closes #118).

### 2026-12-22 — A game's row says which image it runs
Only Docker knew, and the restore runbook named the current pinned image,
which is wrong for an older game. `games.server_image` now records it (D-88,
R-161).

### 2026-12-22 — New games run the reworded server
The pinned game and tools images are now built from empserver-docker 7537e7ed,
which has the rewording of 2026-11-08 and 2026-11-10 (D-79, D-80). They were
built from da6b8b45, which didn't. Games created before this keep their old
image.

### 2026-12-21 — The homepage's game has planes, and a winner
Airfields did nothing, and a finished map simply faded. Planes now fly from
them to bomb rivals, and the winner's land brightens first (D-87, R-157,
R-160).

### 2026-12-21 — The homepage's game has treaties, and better news
Every country fought whichever was nearest, the news showed the newest event
however small, and each visit began with a minute of building. Countries now
sign treaties and break them, with a notice that stays up; news is chosen by
importance and marked on the map; and the page opens on a game already under
way (D-87, R-157, R-158, R-159).

### 2026-12-21 — A pretend game of Empire plays behind the homepage
The homepage had the same faint square grid and slowly moving fog as every
other page. It now has a hex map on which made-up countries play a two-minute
game, over and over. The other pages keep the grid (D-87, R-156, R-157).

### 2026-12-21 — A forbidden word at the start of a word refuses a name
A listed word was refused in a new game's name, a display name or a ship's name
only as a whole word, so `badword2` got through. A name with any word that
begins with one is now refused. Masking still matches whole words. A display
name is checked only when it changes, not on every save of the user
(D-41, D-66, D-85, R-48, R-116, R-145).

### 2026-12-21 — Players are told when a game they reserved is called off
Ending a pending game mailed no one, since only claimed countries were mailed
and a pending game has none. Each active reservation now gets a mail
(D-85, R-155).

### 2026-12-21 — An admin's game can't have an odd world size
Only the player's form refused an odd width or height, which Empire can't use.
`GameOptions` now refuses it for both forms (D-19, R-19).

### 2026-12-21 — The new-game form checks the name as it is typed
A name the server would refuse was reported only after submitting. The form
now asks `GET games/name_check` once typing pauses and shows the answer under
the field (D-85, R-154).

### 2026-12-21 — The new-game form recommends a world size
The countries, size and sectors per country were number boxes, and a new game
defaulted to 10 countries on a 64×32 world, about 2 sectors of sea apart. Each
now has a slider too, changing the countries sets the size recommended for that
many, and the default is 6 countries on the 72×36 world recommended for them.
The advice moved from under the sectors field to a box below
all four choices (D-86, R-153).

### 2026-12-21 — A game's creator chooses how much land each country gets
Every game's countries had a 30-sector home island and two 2-sector ones. The
land per country is now `sectors_per_country`, chosen on both new-game forms,
34 by default, with text that says what it means at that world size. A player's
world needed 100 sectors, land and sea, per country; it now needs room for the
land chosen, by a limit fitted to what fairland can place (`WorldLand`). A
player's world can no longer have one side more than twice the other
(D-85, D-86, R-141, R-152).

### 2026-12-21 — A player's game starts at least 10 minutes ahead
A player could leave the start blank to start as soon as setup finished. The
player's form now requires a start between `PlayerGameCreation::EARLIEST_START`
and `LATEST_START` away, checked in the browser and on the server. Both
new-game forms load the start an hour ahead, rounded up to 10 minutes, where
it was blank until focused, and say under it how far off it is, rewritten
each minute; the end field's fill on focus rounds to 10 minutes, not 5.
The default reminder moved from 24 hours before the start to 4, and
`GameStartJob` now mails each player who reserved when the game starts
(D-85, R-108, R-141, R-150, R-151).

Only admins could create games. Any signed-in player now can, from
`/games/new`, within bounds on world size, countries and update speed, a
per-player cap on pending or running games kept in
`users.max_pending_or_running_games`, a site-wide cap and a daily limit. Each
game records who created it (`games.created_by_id`), and the creator can end
it from the game's page. `GameEnder#declare` accepts a pending game too, and
provisioning, setup and the reminder skip a game that was ended before it was
ready. New game names are checked against the moderation lists
(D-85, R-141–R-149).

### 2026-12-20 — New games have no slave ship
Games used Empire's built-in ship table. New ones load
`config/empire/ship_types`, the same table without that type, through econfig's
`custom_tables`. The manual's sample listings lost its lines. `apropos`, which
searches the server's help files, is now answered by the gateway, so it no
longer has a rate limit of its own (D-84, R-5, R-38, R-39, R-140; #93).

### 2026-12-20 — An open play page recovers the pane updates its websocket missed
The clock, warnings, budget, checklist, unread count and command help's
standing kept what they showed after a missed broadcast until their next one.
`GET play/transcript` now returns them too, and the page replaces those that
changed (D-83, R-139; #109).

### 2026-12-19 — An open play page recovers output its websocket missed
Output broadcast while a page's websocket was dead was missing from the
transcript until a reload. Each output now carries its place in the scrollback,
and the page fetches what it lacks when its stream connects or an output shows
a gap (`GET play/transcript`, `scrollbacks.archived_bytes`; D-83, R-138; #105).

### 2026-12-19 — Passwords in the Empire server's log stay on the VM
Empire logs the password tried when a login is refused, and the last commands
typed when it crashes, which can include the deity's `add` and `edit`. Vector
sent both to BetterStack. The post-deploy hook now adds a step to Vector's
config that withholds them (D-12, R-78).

### 2026-12-19 — The game clock is read when an update is due, not every minute
**refresh status** logged in to every running game each minute, and the game
servers' login lines were most of what idle games sent to BetterStack. Its
every-minute run now reads only games whose next update has come or isn't
known, and an hourly run reads them all. A schedule edit that can't read the
clock clears `next_update_at`, since no run would otherwise follow within a
minute (R-137, D-28, D-75; #107).

### 2026-12-19 — The gateway no longer posts the deity's output to Rails
A deity session had the same output handler as a player's, so the greeting of
every login, about one a minute per running game for **refresh status**, was
posted to Rails, saved to POGO's scrollback and broadcast to a stream no page
reads. `OutputHandler.for` now gives a deity session a handler that drops
everything (R-136, D-75; #107). Deity commands are unaffected: their replies go
back to the caller that ran them.

### 2026-11-25 — Players are mailed the final standings when a game finishes
A finished game's `standings` recorded each country's sector count only, and
only when the world could be read at the finish. They now record every
country's final-turn stats (sectors, civilians, military, money, tech,
research, education, happiness, ships, planes, land units, nukes) through
`FinalStandings`, from the latest saved snapshot when the live read fails.
`Game#finish!` queues `GameMailer#game_finished` for each claimed country:
the reason, the player's place, and the whole table. The last-country-standing
reason names the country instead of its number (D-82, R-31, R-32, R-135).

### 2026-11-12 — An explore click routes into land not owned yet
A click on an `explore` destination more than one step away put in the bare
coordinate when the sector wasn't owned, and Empire refused it, because it
routes an explore only through owned sectors. The click now asks one
`bestpath` to the destination and its six neighbors (`@x,y:1`), and the route
is the destination's own, or the cheapest owned neighbor's with the step into
the destination added (`BestpathOutput.explore_path`). With neither, the line
stays as typed and the status line says why; the response carries
`unreachable` for that (**path from Empire**, D-46, R-75; #102).

### 2026-11-11 — A refused pane refresh is tried again
A pane refresh refused by the per-country rate limit answered 204, the same as
"nothing new", so a pane that had loaded once kept showing the state from
before the command, such as a ship where it no longer was. The refusal now
answers 429 with `Retry-After` (`PaneRateLimit`, shared by the map, nation,
and news and relations controllers), and the page reads that pane again after
the wait, at most `PANE_REFUSED_LIMIT` times in a row (D-18, R-134; #103).
Two changes leave fewer reads to refuse: a page in a hidden tab skips its pane
refreshes until shown, and `EmpireOutputBroadcast.deliver` replaces the prompt
before appending the output, so a page reloading after output already knows a
question is open.

### 2026-11-11 — Routes wrap around the world's edge
Typed routes, the route check, the mobility estimate and the Distribution
layer walked direction letters without wrapping, so a route across the
world's edge stopped at the last sector before it, and the sea route for a
clicked `navigate` destination searched only the sectors the map draws. The
page is now given the world's size, every route walk wraps as Empire does,
and a step across the edge is drawn as two half steps, one at each side of
the map (**map and command line**, **sail route**, R-64, R-65, R-130; #104).
`Empire::Directions.walk` takes the same world size for the comparison in
R-64. A one-step `explore` click across the edge gets its letter too.

### 2026-11-11 — A one-step explore click fills in its route
A click on a sector next to an `explore`'s starting sector put in the bare
coordinate when the sector wasn't owned yet, because `bestpath` routes only
through owned land, and Empire then refused it. The browser now writes that
step's letter and `h` itself, with no `bestpath`, owned or not (**path from
Empire**, D-46 exception by Jamie, R-75). The wider case, exploring into a
sector next to any owned sector, stays open as #102.

### 2026-11-11 — The sector panel's units scroll with it and fold by group
The player's units in the selected sector were in a box of their own under the
sector's figures, scrolling separately. They are now more text in the same
panel, which scrolls as a whole. Each fleet, wing or army heading (and each
kind's units in none) is a disclosure that folds its units away, remembered
by title while the page is open, and units are indented under their heading
(**sector inspector**, R-95).

### 2026-11-11 — The map hover and the sector panel show the same figures
The hover spelled figures as Empire's census does (effic, mobil, min, oil)
while the panel used the sector table's labels (Eff, Mob, Ore, Crude), and
each left out things the other had: the hover had no stock beyond food, the
panel no unfree workers at 0. Both now come from
`MapsHelper#map_cell_stat_groups`, with the panel's labels and order, and leave
out food and fertility in a game without food (R-95). The sector table's
columns follow the same order, which had run from early-game to late-game
importance, and drop Food and Fert in a game without food too; the table
gained a Uw column (R-99).

### 2026-11-11 — A context line above the command field
The prompt block's idle text, "Ready for a new command", became the context
line (D-81, R-133): matching commands, a command's form, or the values the
current argument takes, worked out in the browser from the help catalog
(#90). The catalog gained value types (`EmpireCommands::ValueTypes`): the
designations a player may make and the commodities, which `ArgumentValidator`
now takes its item letters from.

### 2026-11-10 — Command help is worked out in the browser
The help pane and the map asked `GET command_help` about each typed text.
They now work it out in the browser (`command_line_help.js`) from a catalog
the server renders into the page (`EmpireCommands::CommandHelp.catalog`), and
ask the endpoint only for an `info`/`help` manual page (#90). The Ruby logic
moved from `CommandHelpController` into `EmpireCommands::CommandHelp`, which
also took over `SanctuaryHint`; a new criterion, R-132, compares the two
copies over thousands of lines, and R-128 now expects no request for a
command line. `command_help_request.js` and its `REUSE_MS` are gone. Tab
completion reads the same catalog, and the page's standing is replaced when
the server confirms a `break`, so both widen without a reload. A path argument
is now checked for ASCII letters only.

### 2026-11-10 — The gateway says why when a restart closes a session
A deploy restarts the gateway, which closes every Empire session, and the
play page showed only Empire's goodbye, "so long...". The gateway now posts
its own notice instead, saying the site restarted and that the next command
reconnects (the **shut down gateway** rule). Sessions closed at Rails' request
still show Empire's own text.

### 2026-11-10 — A Sent list in the Messages pane
The Messages pane had only an inbox, so a player couldn't see what they had
sent. It now has a Sent list (the **sent list** rule, R-131). Listing each
message's deliveries would have shown the sender which country blocked them,
so `Message` gained `addressed_to`, the names a direct message was sent to,
blocked or not (D-41). Messages sent before the column existed show "To a
country".

### 2026-11-10 — Intercepted messages say "Not sent."
The gateway's answers to `telegram`, `announce`, `wall`, `flash` and `pray`
now start with "Not sent.", because "are sent and read in the Messages pane"
read to a player as if the telegram had gone (D-40).

### 2026-11-10 — Ontology review: wording and completeness
No behavior changed. Jamie accepted D-77 as built, so reading distribution
routes as one `bestpath` per sector in one gateway read is decided, and
**distribution view** is tagged [D]. The **pane read slots** rule lists distribution routes among
the reads that take a slot. ONTOLOGY's numbers gain `MAX_ROUTES`, the
distribution routes limit and `REUSE_MS`, and `VIEW_READ_TIMEOUT` names every
read it bounds. **path from Empire** says the browser, not Rails, works out a
ship's route; **sanctuary hint** names `SanctuaryHint.command_for`. D-56's
list includes distribution routes, R-129 states the `MAX_ROUTES` cap its spec
checks and the per-country limit, which a new request spec checks, and the abuse table gains a row for repeated Distribution reads.

### 2026-11-10 — Signed text and changelogs stay as written
D-80 records which upstream text may be reworded. Following it, the Guide,
God and Novice help pages were removed from empserver-docker and so from the
manual, and the changelog pages and two developer docs went back to their
original wording. A Nazi-era country name was dropped from two credit lists,
and the Plague page's Brownie Scout anecdote was removed at the source, which
left `manual_removals.yml` with no entries.

### 2026-11-08 — Unfree workers, and a serious tone about enslavement
Empire's item `u`, "uncompensated workers", is now "unfree workers" in
empserver-docker's item table, server messages and help pages, and in
Playempire's map labels, sector info pane, plain-English questions and
skills (D-79). The same empserver-docker changes rewrote help-page passages
that joked about enslavement, killing civilians or real people, rewrote the
Guerrilla page, and replaced generic "he" for a player. The manual pages were
regenerated from them (D-44).

### 2026-11-07 — Navigate draws from the flagship, and a click fills in a sea route
Typed direction letters for `navigate` given ships rather than a sector drew
nothing, since the arrow started from the last coordinate typed. They now
start at the flagship, found from the Nation pane's rows by Empire's own
rule, and steps into land the map shows are marked refused. A click on a
destination fills in a fewest-steps sea route worked out in the browser from
the player's own map (`sea_route.js`), a trial against D-46 (D-78). The map's
owned cells now carry their type's navigation rule (`nav`, from `sect-chr`)
for both (**sail route**, **map cell click**, R-130). Issue #100.

### 2026-11-07 — Distribution routes and thresholds on the map
A Distribution button after the map's color layers draws each distributing
sector's route to its center, from Empire's `bestpath` read through a new
gateway read (**distribution view**, **distribution layer**, R-129, D-77).
An owned sector's hover and the sector info pane show its distribution
center and thresholds, from the `xdump sect` row the map already reads.
Issue #91.

### 2026-11-07 — Planes and land units in the sector hover and info pane
`SectorUnits` now groups planes by wing and land units by army as it does
ships by fleet. The sector's hover lists all three kinds, each marker's label
its own kind's, and no marker keeps a hover of its own. The sector info pane
lists each plane with its range, hardening, flags and any nuke, and each land
unit with its fortification, retreat percentage and cargo. A plane or land
unit aboard a ship or land unit appears only under its carrier. The Nation
pane's plane and land unit tables gain number and wing or army columns, as
the ship table had (**units on the map**, **sector inspector**, **Nation
pane**, R-95, R-97, R-127). A unit's stopped note now says what `stop` means:
no repairs or production until the update. Issue #97.

### 2026-11-07 — Ship figures and cargo against capacity
The **nation view** now passes on each ship type's base speed, firing range
and gun limit with the tech they are for, its places for planes and land
units, and its capacity for each item (`type_stats`), all from the
`ship-chr` read it already made. The sector info pane shows each ship's own
speed, range and guns, raised for tech as Empire raises them (`ShipFigures`,
checked against `sstat` in a recorded game), its cargo as load/capacity, and
how many planes and land units it holds (**sector inspector**, R-95). Issue
#98.

### 2026-11-07 — Ships in the sector hover and the sector info pane
The ship marker's own hover named each ship or its type, with no count or
fleet, and the sector info pane showed nothing about ships and stopped after
"In sight" for any sector the player didn't own. `SectorUnits` now groups the
player's ships by sector and fleet from the Nation pane's data, which carries
it as JSON; the sector's own hover lists them by fleet, the ship marker's
label carries the same list with no hover of its own, and the pane lists each
ship's figures, cargo and orders for any sector, owned or not, in a list that
scrolls on its own (**sector inspector**, **units on the map**, R-95, R-97).
Issue #95.

### 2026-11-07 — A unit above the country's tech is listed, not an error
Empire lists a unit type to a country only when its tech reaches the type, so
a captured, bought or deity-built unit above it had no type row and failed the
whole **nation view** read. Such a unit now keeps its type number with no type
fields; the Nation pane shows "unknown type N" and the map counts it military
(R-18, R-97). Issue #101.

### 2026-11-07 — Map unit markers show military or economic, and unfinished or damaged
Each unit marker was a small letter (`s`, `p`, `l`) in a sector's corner,
which read as a dot at normal zoom and repeated what the corner already said.
It is now a rectangle: red if any unit there is a military type, blue if all
are economic, hollow if any is below 100% efficiency (**units on the map**,
R-97). Military is read from each type's own flags and, for a ship, its firing
range, which the gateway now passes on with each unit (**nation view**), so a
game with a changed unit configuration is judged by what its types can do.
New tokens in `_tokens.scss` give the colors (`--pe-unit-*`). Issue #99.

### 2026-11-07 — One help request per typed text
The map and the command help pane each fetched the help reply for the line
being typed, so a pause in typing sent the same request twice. Both now ask
through `command_help_request.js`, which reuses the latest text's reply for a
few seconds (**command help**, R-128). The first part of issue #90; the rest of
it, parsing the line in the browser with no request at all, is still open.

### 2026-11-07 — The Nation pane's ship table shows numbers and fleets, and its tables sort
The ship table gains each ship's number and fleet letter, and every unit table
sorts by a clicked heading, as the sector table does (**Nation pane**, R-127).
The sector table's sorter became `sortable_table_controller.js`, shared by
both, with each table keeping its own sort. Issue #96.

### 2026-11-04 — The gateway's journal numbering continues across restarts
The gateway numbered each country's journaled commands from 1 in memory, and
Rails keeps the first record it gets for a (game, country, sequence). So after
every gateway restart (each deploy), new commands reused numbers Rails already
had and were dropped. That left the budget pane, command history and the
first-session checklist reading old rows until the count passed its earlier
high. Rails now sends the highest sequence it holds when it opens a session
(`journal_after`), and the gateway numbers after it (**open session**, R-37).
Found from issue #94.

### 2026-11-04 — Country names typed in the wrong case are respelled before sending
Empire matches country names case-sensitively, so `declare hos snugglepup`
failed against Snugglepup. Play input now respells a country argument, or the
answer to a question asking for a country, from the game's country names
(**country name case**, R-126). Country names stay unique only with case in
their game, so a word matching two names goes as typed. Settles issue #88.

### 2026-11-01 — The first-session checklist follows the skill's first session
The **first-session checklist**'s steps were break, census, map, explore and
designate. They are now break, the sector table, explore, designate, move and
budget, matching the `how-to-play-empire` skill's first session (R-104). The
sector table step ticks when the player scrolls the map pane to the end of the
table, stored in a new `countries.sector_table_viewed_at` column through
`POST play/sector_table_view`. The move step ticks only for civilians moved
into a sector an earlier `designate` named. The break step no longer warns that
it can't be undone, since there is no alternative to it.

### 2026-11-01 — Manual searches say how many matches Expert hides
With Expert unticked, a search whose matches were all Expert or Server pages
showed an empty list. The search now says how many matches the checkbox is
leaving out, beside a Show Expert pages button that ticks it (R-119). Command
help's Open no longer shows the page read last while the requested one loads;
the modal shows "Loading…" until it arrives. Closes #87.

### 2026-11-01 — The budget pane lays budget out for the sidebar
The **budget pane** showed `budget`'s 70-column text as printed, which wraps
badly at sidebar width. `BudgetReport` now reads its rows, only to arrange
them (D-17): expenses and income as name, detail and amount, each with its
total, then the treasury, amounts grouped by thousands. Output in any other
shape is still shown as printed. The heading is "Budget", with "turn N" beside
it only when the turn is known, rather than "as of turn unknown"; before the
first budget it reads "(unknown - command budget)", the command a button that
fills the command field. Pane headings now keep a gap between title and
subtitle. R-121 updated.

### 2026-10-31 — A map click fills sector arguments offered among alternatives
The **map cell click** rule now fills a coordinate when any alternative of the
current argument is a sector (`distribute`'s `<DISTSECT|.|h>`, `map`'s
`<SECTS|SHIP>`, `launch`'s `<SECT|SHIP>`, `origin`, `fire`, `board`, `radar`,
`lradar`, `start`, `stop`, `starvation`), and when the name carries a role word
after a space (`mission`'s `op sect`). Before, only a plain sector argument
counted. A fill now always replaces the word being typed or goes after the last
space; it used to replace the last coordinate on the line, which overwrote the
first sector of a two-sector command such as `distribute`. R-65's Expect says
both.

### 2026-10-31 — Display name details decided; deity sessions and pending containers stay as built
Jamie accepted D-66 as built: display names of at least 3 characters, unique
ignoring case, not on the reserved list, and refused if the word lists would
mask them; ONTOLOGY's tags move from [P] to [D]. Q-1 is settled as D-75: each
use of the deity session logs in and out. Q-2 is settled as D-76: a game gets
its container and world at creation. No code changed.

### 2026-10-31 — Snapshots and the journal are kept for good
Jamie settled Q-6 as D-74: snapshots and the command journal stay in Postgres
for the life of a game and after, with no cleanup job, on the sizes measured
from vulcan.

### 2026-10-31 — Answers to the ontology review's questions
A pane whose first load fails now retries at most `PANE_RETRY_LIMIT` times,
then says it will be tried again after the next command; it retried forever
before. D-18 and the client contract say that retrying a failed first load
isn't polling. "Won" (a sole first place in the final standings) moves from
D-66 (proposed) into D-33 (decided), and the non-goal about win conditions now
says the app doesn't decide a winner during a game but may later. G-3 and
D-72 say a game varies only in configuration, never in the server's code.

### 2026-10-31 — Ontology review: wording and completeness
No behavior changed. The options invariant now includes whether a game uses
food (R-19). **refresh status** says it runs in development too, queues the
starvation reads and replaces the game clock. **play input** points to all
three rate-limit tiers. `Game`'s associations and **admin destroy**'s list are
complete, and ContainerRestart has its own field table. The display-name
checks and the meaning of "won" that D-66 proposes are tagged [P]. R-22 names
the `restarting` status. CRITERIA's "Decided, not built" heading, whose rows are
all built, is now "Play-page aids", and its Status drops the `bestpath` note
that recordings answered.

### 2026-10-31 — A weekly summary email to admins
Each admin gets a weekly mail with the week's container crashes per game, the
games created, started and finished, and the dashboard's findings when it's sent
(D-73, R-124, R-125). The reconciler now keeps a history of Docker restarts
(`ContainerRestart`), since Docker's own count resets when a container is
started by request.

### 2026-10-31 — Each game says whether it uses food
Games left Empire's NOFOOD option at its compiled-in default, on, so nobody
in any game could starve. `Game#uses_food?` now records the choice, made with
a checkbox when the game is created and kept in `Game#settings`, a new
free-form JSON column for per-game settings (D-72). The econfig always writes
`NOFOOD` (D-71). Whether the starvation read runs and the map offers a Food layer
follow the game row, which replaced matching Empire's "No food is required in
this game" reply. Existing games don't use food. The recording world
for specs uses food, so a real starving sector is recorded.

### 2026-10-30 — Admins change display names on a page
Changing a display name a player had set (D-65) was done from the Rails
console. `/admin/users` now lists every player, and an admin changes or clears
a name there, with the account page's checks (R-123).

### 2026-10-30 — Pane reads leave web threads for output posts
The web role ran Puma's default 3 threads, shared by every game's pages and
the gateway's output posts, and a few slow pane reads could fill them; the
gateway then dropped output for every game. The web role now runs 10, and
pane reads may hold all but `GatewayReadSlots::RESERVED_THREADS` of them at
once. A read that finds no slot free fails at once, as a gateway refusal
(R-122). The output posts still share the process rather than getting one of
their own, which would cost a second Rails process's memory on the VM.

### 2026-10-30 — Free maps and listings are rate-limited
Empire charges nothing for `map`, `census`, `dump` and the other commands
that print a line per sector or unit, so only the site-wide per-address
throttle held them back. They now form a third tier in `EmpireCommandLimit`,
listing, at 100 per 10 minutes per country, counted together rather than per
command (R-38, D-43).

### 2026-10-30 — Budget gets its own pane
The warnings pane held both Empire's `starvation` report and the player's
latest `budget`. Budget isn't a warning and was always there, so it moved to
its own **budget pane** (R-121, its own `budget-pane` stream target). The
warnings pane now shows starvation only when the report names something that
will starve, and "(none)" otherwise (R-100). The first-session checklist's
command names became the buttons that fill the command field, and its `sect`
step was dropped.

### 2026-10-30 — `read` reaches Empire again
`read` was intercepted with the other communication commands, which left
Empire's own notices (attacks, sales, a deity's changes) with no reader. It
now goes through to Empire, whose mailbox holds nothing else once `telegram`
is intercepted (D-40). Empire's new-telegram notice in the transcript puts
`read` in the command field, and the communication replies name the Messages
pane and open it (R-120).

### 2026-10-30 — The map's controls stay put; the manual lists Introductions first
The map pane no longer scrolls as a whole: the controls row stays at its top
and the map and sector table scroll beneath it, inline as already happened
full-size. The inspector beside them is no taller than that space, so its
bottom edge shows (R-95, R-98). Route drawing and keeping a route in sight
scroll the map's own containers rather than the pane. A coordinate clicked in
the sector table selects the sector without scrolling the pane (R-99). The
zoom buttons became icons the size of the layer buttons. The manual's index
lists Introductions, Subjects, Concepts, then Commands (R-119).

### 2026-10-30 — The manual hides Expert pages unless asked
The manual's front page links Sector-types and Syntax above Subjects, out of
Concepts. An Expert checkbox, off at first, hides the pages Empire marks
Expert and the Server chapter; Kill is marked Expert here although Empire
calls it Basic (R-119).

### 2026-10-30 — Map layers become buttons; any sector can be inspected
The map's "Color by" picker and its key line became a row of icon buttons:
None (now the default), Efficiency, Mobility, Civilians, the new Military, and
Food only in a game that can run short of food. The Designation layer was
dropped, since it colored nothing beyond the own/foreign colors every cell
already has (R-96). The "Map" heading row and its Open button went; an icon
button at the end of the controls row opens the map full-size, and "Center on
my capital" became "Show capital" (R-98). A selected cell is boxed in a dotted
line, as is the inspector, instead of underlined over a background that hid a
layer's fill. Any sector can be selected now: one in sight shows its
coordinates and "In sight", one out of sight only its coordinates, and a
second click clears the selection. The inspector spells out the designation
under its letter (R-95).

### 2026-10-29 — The sector inspector keeps only Designate, in two columns
After Jamie's first production game, the sector inspector lost its Distribute,
Census, Move and Build buttons (and Move's and Build's rows of choices,
`MapsHelper::SECTOR_COMMANDS` and `SECTOR_BUILD_KINDS`); Designate is the one
button left. Its figures are two label/value pairs to a row instead of three,
under short labels with the full name on hover, so the panel's width holds
them with no scrolling, and it has even padding on all four sides (R-95).

### 2026-10-29 — Redirection screened where Empire reads it; routes drawn only for a path argument
The gateway refused any command line holding `>` or `|`, which also refused conditions such as `resource * ?min>50`. It now refuses only a word that starts with one outside double quotes, which is where Empire's own parser reads redirection (D-14, R-4). The play page drew a route for direction letters anywhere after the last coordinate, so `designate 0,-2 g` drew a step west; it now draws one only for letters in the argument the command's form spells `<PATH|DESTINATION>` (R-65).

### 2026-10-22 — Display names and country names share one shape
Jamie set the shape of both names: at most `NameFormat::MAX_LENGTH` (19, Empire's own limit) characters of ASCII letters and digits with single spaces between words, starting with a letter, since Empire reads a country argument that starts with a digit as a number (D-70). Country names were up to 19 characters of letters, digits, `-` and `_` with no spaces, and display names 3 to 24 characters that also allowed `-` and `_`. Because a country name can now hold a space, the gateway sends it to `coun` in double quotes and refuses one holding a quote, `EmpireCountryRename` quotes it in `edit c … n`, and the gateway's password filters read a quoted argument as one (R-1, R-7, R-24, R-116). A forum command reference may name a country with spaces, and no longer one with `-` or `_` or a leading digit. Requiring a display name before posting, built under D-66, moved into D-70 as decided; the rest of D-66 is still proposed.

### 2026-10-22 — A finished game names each country's player
Jamie settled how display names relate to countries: during a game players are known only by country to everyone but the deity and the admin, and once it is finished the standings show each country with its player's display name, never an email address (D-69, R-118). This settles what D-65 left open; the rest of D-66 is still proposed.

### 2026-10-22 — Display names and player records; crashed containers on the dashboard; capitals hidden; "pause alerts"; anchored start-now schedules
Players set a public display name once on a new account page, which also shows games started, finished and won (D-65, D-66 proposed details, R-116); the forum names authors by it instead of their email address and requires one before posting (R-117, #78). The game page's roster no longer shows every country's capital, which only the deity should know (R-115, #79). The game-containers service's listing now carries Docker's restart count, restart state and start time, and the admin dashboard reports a container that is crash-looping or was restarted within `AdminAnomalies::RESTART_WINDOW` (D-68, R-82); a weekly admin email that would include these is #80. "Mute notifications" is renamed "Pause alerts" everywhere, column `users.mute_notifications` becoming `pause_alerts`, so it can't be mistaken for a way to silence a person, which is what blocking does. Pausing alerts no longer removes Empire's inform line from the transcript and scrollback (D-61): the line appears unmarked, so it raises no alert, and the same goes for flash; a paused player's unread count now updates too. A game with no start time now gets its creation minute as the first line of its schedule, so a restart no longer moves its update times; the **updates after downtime** rule records that Empire never makes up missed updates (D-67, R-20). New open question Q-9: how blocking affects joining games.

### 2026-10-22 — Join until sanctuary ends; recent past starts mean "now"; times in the browser zone everywhere; one map-click rule
Players can now join a running game by taking a free country at once, until any country in it has left sanctuary (D-64, R-114, #77; `JoinsController`, `Game#join_refusal`). This replaces D-25, "countries are taken only by reserving before the start", which is removed; R-70 (no player-facing claim route) is retired. `GameOptions::START_GRACE` (one minute, [P]) is replaced by `PAST_START_LIMIT` (one hour): a start that recent is stored blank and the game starts once set up, and an earlier one is refused (D-62, R-107). Blank start meaning "start now" moved from [P] to [D]. `GameProvisionJob` rebuilds options with `GameOptions.restore`, so a retry after the start time passes keeps the stored start instead of refusing it. Every page now shows times in the viewer's browser zone (D-63, new R-113, the **times on pages** rule): the admin game page and moderation queue, and the player game page, inbox, forum, snapshots and timeline, which showed UTC or the server's zone; a view spec refuses a time formatted in a view. The inbox's Block button named the other player by email address; it now names their country (the forum's author emails are #78). G-2 now names the game clock as the one place deity-read data reaches players. The click behavior split across the map and command line, sector inspector and path from Empire rules is now one **map cell click** rule, and the map's pointer shows a crosshair when a click will fill the command and a pointing hand when it will select (R-65). D-41 no longer lists muting as moderation. Wording fixes from an ontology review: the payload `kind` row, missing stream targets, rate limits and background jobs, nullable columns, R-44's alert.

### 2026-10-21 — Sector table filter removed
The sector table's text filter (by designation or coordinates) is gone; the
table sorts only (R-99). Jamie didn't expect to need it. It was removed in a
commit of its own so it can be reverted alone.

### 2026-10-21 — The transcript holds only the conversation with Empire; map pane trimmed
D-61: the transcript shows only Empire's text and the player's own commands and
answers. Removed from it: the turn divider (R-91 retired; the sidebar clock shows
the turn), the sanctuary hint line (the hint stays in the help pane, R-111), the
app's "New message from …" inform (a hidden alert in `#tab-alert-feed` now drives
the hidden-tab count, R-94), and the "(empty answer)" note. Refusals moved to a
status line under the command field (R-112). On the map pane, the sector panel is
blank until a sector is chosen and denser; the map shows a pointing hand and its
text can't be selected; the tier key and the pan arrows are gone; zoom buttons are
bordered; "Center" and "Color" are spelled the American way. Sector table columns
run sect, des, eff, mob, civ, mil, food, fert, ore, gold, iron, crude, uran, oil,
dust, and the panel's in-ground figures follow the same order.

### 2026-10-21 — Sanctuary hint
A country in sanctuary that typed `map` got Empire's typo reply, because Empire
hides commands whose permission bits the country lacks. Added the **sanctuary
hint** (D-60, R-111): `SanctuaryHint` and a `hint` field on the help pane's
no-match response.

### 2026-10-21 — Sector inspector becomes a panel beside the map; sidebar and guide fixes from playing
Changes from Jamie's first play of the aids. The sector inspector (R-95) was a
popup card with a Close button that moved left or right of the click; it is now
a panel always to the right of the map, shows a placeholder when nothing owned is
selected, and lists the in-ground resources (`MapsHelper::SECTOR_GROUND_COLUMNS`,
shared with the sector table; `map_cell_sector_json` had never carried them). A
click that fills a sector argument no longer also selects the sector. The sector
table (R-99) sorts descending on a heading's first click. The Nation pane no longer
cuts off values under always-on scrollbars (R-109), and shows last login in
relative terms (R-110). The player guide on `/manual/<topic>` was escaped, because
`ManualController#show` printed a `render_to_string` result as text; it now reads
the guide from a fixed list of files (`ManualController::OVERLAYS`) and prints it
through Rails' `sanitize`. Added R-109 and R-110.

### 2026-10-21 — Sector table, news and relations, first-session checklist and route preview built; every play-page aid done
R-75, R-99, R-101, R-104 and R-105 are now `automated`, which finishes D-56 and closes #53.
- Sector table: under the map, from the map's own `xdump sect` read; sorting and filtering are in the browser and survive map refreshes through `sessionStorage`.
- News and relations: one pane request on the player's own session. The gateway gained `GET …/own-relations` (`PlayerRelationsView`), Empire-masked for that country; the deity-only `/relations` is unchanged.
- First-session checklist: steps tick from the country's `commands` rows by Empire's prefix rule, refreshed by `CommandJournal`. Jamie decided the dismissal lives on the country (`checklist_dismissed_at`), not in the browser.
- Route preview: a clicked destination for `move`/`explore` runs `bestpath` on the player's own session through `RoutePreviewsController`, and the direction letters go into the command line; any failure inserts the coordinate. Before this, a click at that argument inserted nothing.
- R-105's spec lists every command word the code sends on its own and checks each player-session one costs 0 BTUs in the generated command table.

### 2026-10-20 — Map layers, units on the map, map navigation, warnings pane and "while you were away" built
R-96, R-97, R-98, R-100 and R-102 are now `automated`.
- The map aids run in the browser in `map_interaction_controller.js`, from data already on the page: each cell's `data-sector` for the layers, and the Nation pane's rows for unit markers and the capital. Their controls sit in the map dialog, so they work in the sidebar and the modal. The play page grid's main column became `minmax(0, 1fr)` so a wide map scrolls inside its pane instead of widening the page.
- The warnings pane: `GameStatusRefresher` enqueues a `StarvationReadJob` per claimed country when the turn advances; it runs `starvation` on the country's own session, at most once per `StarvationReadJob::MIN_INTERVAL`, and stores the output on three new `countries` columns. The budget section shows the country's latest `budget` from `commands`, and `CommandJournal` refreshes the pane when the player types one. The page never runs `budget` (D-58).
- "While you were away": Jamie decided `last_seen_turn`; `last_seen_at` was added beside it because messages and news carry times. A heartbeat (`SeenController`) keeps both current while the page is open. Headlines come through a new gateway read, `NewsView` (`GET …/news`), loaded once after the other panes (`data-pane-once`).

### 2026-10-20 — Finishing a game stops its container
D-30 said a finished game's container kept running until the game was destroyed, while the admin warnings list (`GameReconciler`) reported a finished game with a running container as drift, so every finished game showed there. Nothing reads a finished game's world, and a running container kept advancing turns past the final standings, so D-30 now has `Game#finish!` queue `GameContainerStopJob`, which stops the container and keeps its volumes (R-32). The reconciler is unchanged; it now reports a finished game's running container only when the stop failed or an admin started it again.

### 2026-10-20 — Game start and end times are entered in the admin's own time zone; a past start is refused
The new-game form labelled its times UTC while the field looks like local time, so an admin in US Eastern typed 19:00 and got a start four hours in the past; setup then finished and the game began at once with no reservations. The form now reads the times in the browser's time zone (a Stimulus controller sends the zone name; the server resolves the offset for the chosen date), refuses a missing or unknown zone, and `GameOptions` refuses a start more than `START_GRACE` (one minute) in the past (R-107). Each time field's label names the zone, and focusing an empty one fills in the current local time rounded up to 5 minutes (R-108); it fills on focus rather than at page load so an untouched field stays blank, which still means "start at once", and the value is fresh. The admin game page shows times in the viewer's zone. Blank `starts_at` behaves as before: the game goes running when setup finishes.

### 2026-10-20 — The inspector's Move and Build make the player pick; bin/dev starts the gateway
Jamie decided that `move` and `build` get no default argument. The sector
inspector's `move c`, `move f` and `build s` buttons became a Move and a Build
button that each open a row of choices (the sector's commodities above 0, or
`MapsHelper::SECTOR_BUILD_KINDS`), and nothing is filled until the player
picks (R-95). Separately, `Procfile.dev` now starts the gateway, bound to
127.0.0.1, so a game created in development can finish setup without a second
terminal.

### 2026-10-20 — Sector inspector, hidden-tab alerts and question choices built
Built the **hidden-tab alerts** (R-94), **sector inspector** (R-95) and
**question choices** (R-103); all three rows are now `automated`.
- A new `command#prefill` action fills the command field without sending; the
  inspector's buttons and the answer buttons both use it (D-57).
- Every cell click and coordinate-link click now selects the sector, so link
  clicks now select and highlight as the linked coordinates rule asked. Owned
  sectors get a card built from the map pane's own `data-sector`; its buttons
  are `MapsHelper::SECTOR_COMMANDS`.
- The server marks flash and inform lines `data-alert`
  (`EmpireHelper::ALERT_KINDS`), and `tab_alerts_controller.js` counts only
  those while the page is hidden, so the browser never reads Empire's text
  (D-17). Notifications are opt-in per browser.
- `PromptTranslator` rules may carry a list of choices, each checked against
  the C that reads the answer; an empty answer is never offered.

### 2026-10-20 — Tab in the command field is reserved for completion
Jamie decided, as part of D-59, that Tab in the command field belongs to
completion and never moves focus to the next control. The code already
behaved this way (R-67's specs check focus stays put); ONTOLOGY's
**autocomplete** rule, R-67's Expect and D-59's scope now say so, along with
Shift-Tab still leaving the field, which Jamie also accepted.

### 2026-10-20 — First four play-page aids built, and the keyboard rule
Built the **game clock** (R-90), **turn divider** (R-91), **command history**
(R-92), **linked coordinates** (R-93) and **command field keeps the keyboard**
(R-106); all five rows are now `automated`, D-59 is built, and D-56 is partly
built.
- `GameStatusRefresher`, after commit, replaces the new `plays/_clock` pane
  (`EmpireOutputBroadcast::CLOCK`) on every country stream when the turn or
  next update time changes, and on a new turn sends the divider as a new
  `"turn"` payload kind through `EmpireOutputBroadcast.deliver`, so it is saved
  to scrollback too. The first reading of a turn announces nothing.
- History comes from `Command.history_lines`, capped at the new
  `Command::HISTORY_LIMIT`; this settles the proposal to take it from the
  player's `commands` rows.
- Coordinates are linked when x+y is even and they aren't part of a range,
  list or decimal; a link click goes through the map's own cell-click path
  (`activateCell`). Cell clicks don't yet select or highlight a sector, so
  neither do link clicks; that arrives with the sector inspector.
- `/` now types itself rather than only moving to the field. Jamie accepted
  the keyboard exceptions that were proposed with D-59 and built here
  (modifier keys, Shift with an arrow, Tab, Enter and Space on focused
  controls), and up and down stepping history while an answer is typed.

### 2026-10-20 — On the play page, typing goes to the command field
Jamie decided D-59: with no modal open and no other text field focused, keys
typed on the play page go to the command field wherever the player clicked,
with up and down stepping through command history and left and right moving
the cursor. Until now only Tab and `/`, pressed while nothing had focus, moved
there. New rule **command field keeps the keyboard** (R-106, not yet covered);
**command history** (R-92) now also says down past the newest returns to the
line being typed. The exceptions for modifier keys and for Tab, Enter and
Space on a focused button are proposed, not decided.

### 2026-10-20 — Play-page aids decided, not yet built
Jamie decided fifteen additions to the play page, all wanted, with only their
order open: D-56, the Play-page aids rules in ONTOLOGY, and R-90 to R-104 in
CRITERIA, all `not yet covered`. Route preview (R-75) joins them. Jamie also
decided D-57 (every aid prefills rather than sends) and D-58 (the app never
runs a command that costs BTUs on its own, with R-105 to check it), which
settles Q-7, raised the same day: the warnings pane shows `starvation` and
`budget` output as Empire printed it, labeled with its turn, and `budget`
output appears only after the player types the command. Jamie settled Q-8,
also raised that day, by narrowing D-17 from "command output isn't parsed" to
"never parsed to learn game state", so linking coordinates in output is
allowed; a click on one acts as a click on that map cell. Issues will be
filed later; none exist yet. Routes and stream targets for each aid go into the
interface section when it is built.

### 2026-10-18 — Design-doc review after the container work
A review of the whole repo for loose ends after the container changes.
CRITERIA moved R-73, R-74, R-76 and R-86, all built and automated, out of
"Decided, not built", and its manual checks name "a development game" in
place of the removed `alpha`. RATIONALE's D-20 is split into one bullet per
reason, with the same content. A row for a compromised game server (R-85,
R-87, R-88) joins the abuse table. `R2BackupUploader` takes its keep count
from `GameOptions::BACKUP_KEEP`, which ONTOLOGY already named, in place of an
`EMPIRE_BACKUP_KEEP` lookup nothing set in the web role. `rake game:start` and
`game:stop` now keep the game's status in step the way the admin buttons do.
`rake game:destroy`, which removed the container but left the row and volumes,
is gone: the admin page is the one way to destroy a game (D-55).
`docs/restore-runbook.md` is rewritten for a game image with no shell and an
unprivileged server. Jamie decided D-55's proposal that a destroyed game's
reports are kept with no game.

### 2026-10-18 — The admin anomalies list shows drift and which part is down
The anomalies list now separates the game-containers service not answering
from Docker not answering it (`ContainerManager#availability`), and, when both
answer, lists `GameReconciler`'s drift: a left-over container, a missing one,
or a state that doesn't match the game's status (R-82). Backup upload failures
(an archive that can't be read, an upload R2 refuses) go to Sentry as well as
the log (R-53), after production uploads had failed unseen since August.

### 2026-10-18 — Only the game-containers service has Docker access

The web role reached Docker through `tecnativa/docker-socket-proxy`, which
filters by API section, not by what a request asks for, so whoever controlled
the web process could create a container that mounts the host's filesystem.
Now a new Kamal role, `game-containers` (`bin/game-containers`, a Rack app in
the app image that loads no Rails), is the only thing with the Docker socket.
`ContainerManager` became its HTTP client, with the same methods, and the
Docker command-line code moved, mostly unchanged, to `GameContainers::Docker`
in `game_containers/lib`. Each request names a game by id and carries only
checked data; Docker builds every setting. Only the web role and the service
hold `GAME_CONTAINERS_SECRET`. Listing a game's archives moved from
`docker exec` to a short-lived container, so it works in production too. The
socket proxy accessory and `DOCKER_HOST` are gone, and `bin/dev` starts the
service. `bin/check-game-containers` now probes the service and the web role
instead of the proxy. New criterion R-89; D-20 rewritten for the new layout.
Closes #72.

### 2026-10-18 — The game image has no shell

The game image (`empserver-docker` da6b8b45) is built on an empty base and
holds only Empire's programs, the C libraries they load, and `empire-backup`,
a static C program that replaces the shell-script pre-update hook
(`config/empire/pre_update_hook`, deleted). Empire runs the hook through
`system()`, which starts `/bin/sh`, so the image's `/bin/sh` is
`empire-backup` too and accepts only the command that runs the backup; the
alternative, patching Empire's `system()` call, would have changed the
vendored C. With no shell for the image's entrypoint script, the provisioner
builds a world by running `files -f` and `fairland` directly
(`ContainerManager#create_world`, `GameOptions#fairland_args`), so the
world-generation variables left the container environment. The helpers that
write and read volume files moved to a separate tools image, which the
pre-app-boot hook also pulls. gVisor and unikernels were considered and set
aside (RATIONALE, Deliberately left out). New criterion
R-88; R-21 and R-86 widened. Closes #74.

### 2026-10-18 — Game containers run unprivileged

The empserver image ran everything as root, and game containers kept
Docker's default capabilities and a writable filesystem. The image
(`empserver-docker` b960abae) now runs as an `empire` user, uid 10001, which
owns the data directory, `/backup` and `/volume`. Every container
`ContainerManager` runs, games and helpers alike, carries `SECURITY_OPTIONS`:
no capabilities, no new privileges, a read-only filesystem outside its
volumes, a process limit and no core dumps. The helpers that write config
mount the volume at `/volume` instead of `/config`, since a new volume takes
the owner of its mount point and only `/volume` is owned by `empire`. The
archive reader gained `--network none` and the memory limit the other helpers
had. `.kamal/hooks/pre-app-boot` now also pulls the pinned image, which
nothing had fetched since the `alpha` accessory went. New criteria R-86 and
R-87; the command table's header names the new commit. Closes #73.

### 2026-10-18 — Game containers get a network of their own

Game containers joined the `kamal` network, which every role and accessory is
on, including the socket proxy, which answers anyone who can reach it. Code
running inside a game container could therefore create containers, and so get
root on the host. They now join `playempire-games` instead
(`EMPIRE_CONTAINER_NETWORK`), which the gateway role joins as a second network
and nothing else does. `.kamal/hooks/pre-app-boot` creates it with
`--internal` and with no host address on its bridge
(`com.docker.network.bridge.inhibit_ipv4`), so game containers also reach
neither the host nor the internet. New invariant and criterion R-85; D-20 records the layouts
considered. Closes #71.

### 2026-10-18 — The `alpha` accessory is gone; every game is app-created

Production's first game, `alpha`, ran as the Kamal accessory `empire-alpha`,
configured from `config/deploy.yml` and `config/empire/*.erb`. Nobody was
playing it, so it was removed: its Game row, container, volumes and Kamal
files on the host, and its block in `config/deploy.yml`. The empserver image
stays on the host for new games. With no game left on an accessory, the code
for one went too: `Game#backup_container_name` (which fell back to
`empire_host` as a container name) gave way to `container_name`, the unused
`config/empire/schedule.erb` was deleted (`ScheduleRenderer` writes
schedules), and the specs that pinned the empserver image read it from
`ContainerManager::PRODUCTION_IMAGE` rather than from the accessory. Touched
D-20 and the container, reconcile, edit-schedule and backup-upload text in
ONTOLOGY.

### 2026-10-17 — Capitals are stored in Postgres when a game is created

The gateway read fairland's `newcap_script` from one path in its environment
(`EMPIRE_NEWCAP_SCRIPT`, a read-only mount of `alpha`'s data volume) for any
game not yet set up, so a second game would have been set up with `alpha`'s
capitals. `GameProvisioner` now reads the script from the game's own data
volume once its container is ready, checks it has `num_countries` capitals,
and stores them in the new `planned_capitals` table; `GameSetup` reads them
from there. The gateway's `/games/:g/capitals`, Rails'
`/internal/games/:name/capitals`, `EMPIRE_NEWCAP_SCRIPT` and the gateway's
volume mount are gone, and `CapitalPlan` moved from the gateway into Rails.
R-76 is automated. #51.

### 2026-10-17 — App-created game containers work in production

A game's config files moved from `tmp/empire-configs/<name>/`, bind-mounted
into its container, to a named volume `<name>-config` that
`ContainerManager#write_config` fills from a short-lived container. The bind
mount named a path inside the web container, which the Docker host doesn't
have. Containers join `EMPIRE_CONTAINER_NETWORK` (production: `kamal`) so the
gateway reaches them by name, or publish a localhost port in development,
where the gateway runs on the host and couldn't resolve a container name.
**Edit schedule** reads and writes the volume. D-20 is built; R-74 is
automated. #50.

### 2026-10-17 — Creating a game no longer waits for its container

`GameOrchestrator#call` ran the whole creation inside the admin's request,
including up to 60 seconds polling the container log. The request now writes
the `pending` row and queues `GameProvisionJob` with the options; the job
(`GameProvisioner`) renders the config files, creates and starts the
container, and runs itself again every `READY_WAIT` until the container
accepts connections, then queues `GameSetupJob`. Every step can repeat, so a
retry never makes a second container. The 60-second deadline became
`READY_WAIT` × `READY_ATTEMPTS`. #62.

### 2026-10-17 — Admin stop and start set and clear `stopped`

Stopping a game's container left the game `running`. Stop now sets `stopped`
and records the status it replaced in the new `status_before_stop`; start
restores it, and queues `GameStartJob` again for a pending game whose start
went by while stopped. D-32 is built; R-73 is automated. #49.

### 2026-10-17 — The socket proxy allows volume calls; D-20 says what it protects

The production socket proxy gained `VOLUMES`, so a destroyed app-created
game's volumes can be removed (D-55). D-20 described the proxy as though it
contained the web process; it filters API sections, not request contents,
and container calls alone already let the web role mount any volume or host
path. D-20 now says the fixed container template is what limits a game
container and the proxy guards against mistakes, not an attacker.
`remove_volumes` refuses any name that isn't `playempire-game-<id>`. #50.

### 2026-10-17 — The admin anomalies list says when Docker or the gateway is unreachable

`ContainerManager#available?` now kills a `docker info` that runs past
`AVAILABILITY_TIMEOUT`, which also bounds the jobs that call it, and
`EmpireGateway.up?` reads the gateway's `/up` with a short timeout. Either
failing is a finding with no game. R-82 grew. #67.

### 2026-10-17 — The admin anomalies list names a game with no recent backup in R2

`games.backup_uploaded_at` is new, stamped by `R2BackupUploader` after each
upload, so the dashboard reads a column rather than listing R2 per page
view. A running game with no upload for `STALLED_INTERVALS` update
intervals (at least `BACKUP_MINIMUM_WAIT`) is flagged. R-53 and R-82 grew.
#66.

### 2026-10-17 — The admin dashboard shows each game's players and sign-ups

New criterion R-84, with `Game#waiting_reservations` for sign-ups that hold
no country. #69.

### 2026-10-17 — The admin dashboard lists players active this week

From `sessions.last_used_at`, which sign-in already stamped, so no new
state. New criterion R-83. #68.

### 2026-10-17 — The admin anomalies list names a game whose turns stopped

`AdminAnomalies` now also flags a running game whose `next_update_at` is
overdue past `UPDATE_GRACE`, or whose `last_update_at` is older than
`STALLED_INTERVALS` update intervals. R-82 grew to cover it. #65.

### 2026-10-17 — Archives leave out server.log, and the hook trims it

Empire's `server.log` sits in the data directory and nothing trimmed it, so
it grew by about 2 MB a day per game and every archive carried all of it.
The hook now excludes it from the archive and cuts it to its last 1 MB once
it passes 4 MB, rewriting in place because the server holds it open with
`O_APPEND`. A Kamal accessory picks up the new hook at its next boot. #70.

### 2026-10-17 — A game container's memory ceiling drops from 512m to 64m

`ContainerManager::MEMORY_LIMIT` was a guess. Measured on a local 64x32 game
after 38 hours of 10-minute updates: `emp_server` peaked at 3 MB resident and
the container at 10 MB, backup `tar` and page cache included; the world
files are about 600 KB and grow with sectors and countries. 64m keeps several
times that for larger worlds while letting one runaway game take far less of
the VM.

### 2026-10-17 — A lock keeps a game's deity session to one user at a time

D-9 is built. Every deity session caller now goes through `DeitySession.open`,
which takes a lock row on `games` (`deity_locked_until`, `deity_lock_token`)
before opening and releases it after closing; a caller that can't get it
within its wait gets `DeitySession::Busy`. A lock row rather than an advisory
lock because of the transaction-mode pooler. The admin dashboard gained an
anomalies list (R-82), whose first check is a lock that expired without
being released. R-71 moved from not yet covered to automated. #46; further
dashboard checks are #65–#69.

### 2026-10-17 — Destroying a game deletes its record, and its volumes

Destroy removed the container first and then failed on foreign keys for any
game with snapshots, slices, reports or serious matches, leaving a row with
no container. It also left the container's named volumes behind, since
`docker rm -v` removes only anonymous ones. Now every `Game` association is
`dependent: :destroy` except reports, which are nullified (D-41); the admin
types the game's name to confirm; the row goes first and
`GameContainerRemovalJob` removes the container and both volumes. Jobs
queued for a destroyed record are discarded. New decision D-55; R-56's
destroy case is now specced. #43.

### 2026-10-17 — A game stores its update interval

`games.update_minutes` is new, written from `GameOptions` at creation and
reset by **edit schedule** from the schedule's first repeating line.
`Game#update_frequency` says "every N minutes" when it is set and falls back
to the ETUs per update otherwise, which is what a Kamal accessory game created
before the column shows. The alternative, working the interval out from
successive `next_update_at` values, needs no state but is wrong across a pause
or a reschedule. R-19 and R-56 grew to cover it; D-19's reason names it. #63.

### 2026-10-17 — Backups reach R2 for a game on a Kamal accessory

`BackupUploadJob` and `BackupFreshnessJob` selected only games with a
`container_name`, which a Kamal accessory doesn't have, so production's
`alpha` archives were never copied to R2 and never checked (confirmed in
production: `container_name` nil, the R2 prefix empty). Both now use
`Game#backup_container_name`: the `container_name`, or else the `empire_host`,
which for an accessory is its container's name; Kamal names its `-backup`
volume to match (D-38, R-52, R-53). Closes #64.

### 2026-10-17 — An admin can declare a game finished

The admin game page has a Finish form for a running game. `GameEnder#declare`
records the admin's reason, standings read and ranked as the evaluator does
(none if the world can't be read), and the admin in the new
`games.finished_by_id` (D-30, R-77). Closes #52.

### 2026-10-17 — The player-facing claim route is gone

`/games/:name/claim` and `ClaimsController` are removed, with the Claim links
on the games list and game page. `CountryClaim` stays, as the service
`GameStartJob` uses to turn reservations into countries. Controllers that
sent a player with no country to the claim page send them to the game's page
instead (D-25, R-70). Closes #48.

### 2026-10-17 — A play line is written only at the prompt it was checked against

`PlaysController` moderates a line and applies the command limits by the
prompt it last read from the gateway, and the prompt can change before the
gateway writes the line (a question arriving first, another tab's line going
ahead). It now sends that prompt with the line, and `Session#send_line`
refuses the line unsent when the prompt it reaches differs. Without it, a
masked ship name typed ahead of `name`'s `Name?` question, or a limited
command sent as if it were an answer, went through unchecked. New criterion
R-81.

### 2026-10-17 — Forum posting is rate-limited

Each player may start 3 threads an hour and post 10 replies in 10 minutes
(`rate_limit` in the two forum controllers), and rack-attack's `forum/ip`
throttle caps forum writes from one address at 30 in 10 minutes. Settles Q-3
as D-54; new criterion R-80. Closes #55.

### 2026-10-17 — A ship name typed at the `Name?` question is moderated

`NameModeration` also checks the answer to `name`'s `Name?` question, using
the session's question and `running_command`, and takes `name`'s minimum
abbreviation from `PrefixResolver` (D-53). Settles Q-4 under D-41, with no
new decision (R-48). Closes #56.

### 2026-10-17 — Snapshot capture and backup checks key on updates that ran

The status refresh moves `next_update_at` to the following update within a
minute of each one, so `WorldSnapshotCaptureJob` (which waited for it to be
2 minutes past) and `BackupFreshnessJob` (5 minutes) almost never acted.
Capture now runs for any turn with no snapshot; `WorldSnapshotCaptureJob::GRACE_PERIOD`
is gone, since an update holds the lock every command needs. The refresh
records `games.last_update_at` when the turn advances, and the freshness
check looks back to it, or to a scheduled update that never ran (R-30, R-40,
R-52). Not confirmed against production's snapshot count. Closes #45.

### 2026-10-17 — Prefix matching has one source

`EmpireCommandLimit` takes its minimum abbreviations from the new
`PrefixResolver.minimum_abbreviation`, and a spec checks each
`Empire::Interceptions` entry against it. Settles Q-5 as D-53. The check
found `info` and `help` one character short: `i` and `he` are ambiguous on
the server (`improve`, `headlines`), so they are now forwarded and the server
says so, as R-5 requires. Closes #57.

### 2026-10-17 — A game's maximum BTUs reaches its econfig

`GameOptions#container_env` carries `EMPIRE_MAX_BTUS` and
`config/empire/econfig.erb` writes `max_btus`, so a game no longer runs
Empire's compiled-in 640 whatever its row says. The admin form offers it, and
`empire-alpha` in `config/deploy.yml` sets it. A spec checks that every
variable the Empire templates read is in `container_env` and in each game
accessory's env (D-19, R-19). Closes #44.

### 2026-10-17 — Ending evaluation keeps up with each game's own update pace

`GameEvaluationJob` runs every minute instead of every 10 minutes, and the
`last_standing` rule reads the world only when the turn has advanced past the
new `games.ending_checked_turn`. A game with updates faster than the default
was checked less than once per update (D-31, R-72). Closes #60.

### 2026-10-17 — The gateway no longer receives the deity password with a game's address

`GET /internal/games/:name/connection` stops returning `deity_password`, and
the gateway's cached connection details hold only host and port. Rails still
sends the deity password in each open-session request, the only place the
gateway used it, so the gateway holds no password between sessions (D-10,
R-78). Closes #47.

### 2026-10-17 — A silenced command's question arrives without its output

While a password-bearing `edit` is silenced, the gateway drops its output at
argument prompts too, and delivers the question alone, so whoever runs it can
still answer. `edit c <n>` with no key prints the nation record, password
included, before asking for a key; that part was delivered. Closes R-78's
last known hole (D-12). Closes #41.

### 2026-10-17 — Ending evaluation and container reconciliation are scheduled

`config/recurring.yml` runs `GameEvaluationJob` and `GameReconciliationJob`
every 10 minutes in production, the default update pace (D-31). The
reconciler now compares only games with a `container_name`: a game on a Kamal
accessory has no labeled container, so it would have been reported missing on
every run. Closes #42; per-game pacing is #60.

### 2026-10-17 — Ending evaluation reads the decoded world

`GameEnder` reads the `sect` and `nat` tables through the gateway's decoded
`/world` read, replacing raw `xdump nat *` and `xdump sect *` through the
command endpoint and its own parser, which never read a record. Passwords no
longer reach Rails on this path, closing one of R-78's two known holes. The
standings it records changed from each country's status to its sector count,
ranked most first, matching the finished page's ranking (D-33). Closes #40.

### 2026-10-17 — Specs name the criteria they check; coverage enforced

Specs that check a CRITERIA row now carry `# R-n` (or `# U-n`) above the
block (D-52). `spec/docs/criteria_coverage_spec.rb` fails when an `automated`
row has no labeled spec, a label names a row that is missing or not
`automated`, a label is malformed or nested inside a block labeled with a
different row, or an Instrument cell isn't one of the four forms. Labeling
showed nothing checks the generated command table itself, so R-57 moved from
`automated` to `not yet covered`; eleven other rows' gaps were added to the
Status section and #54. Closes #58.

### 2026-10-17 — Old planning documents retired; references swept

Comments, spec descriptions and config comments in about 95 files cited
`PLAN.md` sections, phase letters and work-unit IDs. Each now cites a D-n or
an open issue, or says in plain words what it meant. The verified facts about
Empire 4.4.1 in `PLAN.md`, `MVP_CHECKLIST.md` and the old `working/CLAUDE.md`
moved into the `empire-server` skill, mostly into a new
`references/running-the-server.md` (pacing, `docker pause`, backups and
`empdump`, econfig, creating countries). `PLAN.md`, `ROADMAP.md` and
`MVP_CHECKLIST.md` moved to `working/archived/`. Also corrected: CLAUDE.md
§ Launch gate now names the admin and development exemptions; `Masking` and
`R2BackupUploader` comments now match the column name and the R2 key layout.
Closes #59.

### 2026-10-17 — Design docs converted to ONTOLOGY / CRITERIA / RATIONALE / LOG

`docs/ONTOLOGY.md`, `docs/CRITERIA.md`, `docs/RATIONALE.md` and this log
replace `working/PLAN.md`, `working/MVP_CHECKLIST.md` and `working/ROADMAP.md`
as the design reference. The new docs describe the code. Where the old
documents disagreed with it:

- **Deity session.** PLAN designed one permanent deity session per game. The code opens one per use and closes it, and concurrent callers can share and close each other's. Settled as D-9 (one user at a time); lifetime left as Q-1. #46.
- **Deity password in the gateway.** PLAN kept it in Rails. `/internal/.../connection` returns it, unused. #47.
- **Password field removed in the decoder.** `GameEnder` bypasses the decoder with raw `xdump nat *`. #40.
- **Silenced output.** Output a password-bearing `edit` prints before its first question is delivered. #41.
- **Ending evaluation and reconciliation** exist but are unscheduled. Evaluation frequency settled as D-31. #42.
- **Admin "declare finished"** (planned in Phase Z) was never built. #52.
- **Options agreement.** `max_btus` isn't rendered into econfig. #44.
- **Reservations.** Phase U separated reservations so pending games wouldn't hold containers. They do; recorded as Q-2.
- **Claiming.** `/claim` works on pending and finished games. Settled as D-25: countries only by reservation before the start. #48.
- **Admin destroy** deletes volumes, then fails on foreign keys. #43.
- **`stopped`** is never set. Settled as D-32. #49.
- **Game containers.** PLAN's separate orchestrator process wasn't built; container management lives in the web process. App-created containers work only in development; production's game is a Kamal accessory. Settled as D-20 (the app creates containers in both). #50.
- **Pathfinding.** Phase AF planned a pathfinder in Rails. Settled as D-46: Empire's own `bestpath`, asked on the player's session; the Rails pathfinder moves to "deliberately left out". #53.
- **Prefix matching.** Phase X decided one rule; there are three copies. Q-5, #57.
- **CLAUDE.md § Launch gate** omits the admin and development exemptions. #59.
- **Suspected:** snapshot capture and backup freshness may rarely run, because both key on `next_update_at`. #45.

Also decided today: specs keep the Rails layout and name criteria in `# R-n`
comments (D-52, #58); GitHub Issues is the tracker, starting with #40–#59.
Still to do in this conversion: sweep the back-references and retire the old
documents (#59).

### 2026-10-03 — Domain moved from playempire.org to playempire.net

`.org` now redirects at Cloudflare's edge. Mail is sent from
`mail.playempire.net`. (Phase AG.)

### 2026-09-27 — Questions translated; question state shown; mobility estimate

The gateway began reporting the running command's first word and the open
question. The Send area shows Empire's question with a plain-English meaning,
and Enter on an empty line answers it after a delay. `PromptInventory` and
`prompt_catalog.yml` made translation coverage a spec (D-47). The route check
and mobility estimate were added (D-48). The panes became non-modal dialogs
promoted to modals, replacing the full-page Map/Nation/Messages links. The
manual opens in a popup from the help pane. (Phases AJ, AK.)

### 2026-09-26 — Site navigation

Homepage sign-in links once launched; admin forum categories; Tab and `/`
focus the command line; Tab completes the first word from the commands the
country can see; a finished game's page became public with standings ranked
by sectors (D-33); a persistent nav. (Phase AJ.)

### 2026-09-25 — Forum, game references, animated slices

Forum with categories, threads and Markdown posts. `SeriousMatch` and
`Report` became polymorphic across messages and posts, so one moderation
implementation serves both (D-42). Game references and static embeds; slices
rendered to GIF in a job and cached by key. (Phase AE.)

### 2026-09-23/24 — Communication moved into Rails, with moderation

`telegram`, `announce`, `flash`, `wall`, `pray`, `read` and `wire` are
intercepted, replacing Empire's own telegrams with Rails messages. Allies are
read live from Empire's relations. Added blocking, muting, reports, the two
word lists, `name` moderation, `declare` rate-limiting and the admin queue
(D-40, D-41). The LLM pass planned last (AD11) was skipped. (Phase AD.)

### 2026-09-23 — Command journal and replay timeline

The gateway records each command on the live player path with its output;
Rails stores it keyed on (game, country, sequence). `WorldReader` combines
snapshots and journal; the timeline replays a game turn by turn. One
history-visibility predicate shared by all callers (D-35, D-36). (Phase AC.)

### 2026-09-14 — World snapshots; archives copied to R2

Snapshots from the deity session's decoded tables, full every
`FULL_INTERVAL` with deltas (D-34). `R2BackupUploader` copies each game's
newest archive to R2. (Phases AA, AB.)

### 2026-09-13 — Games list; map wired to the command line; backups checked

The games list shows status, roster, seats and world shape, with turn and
next update cached by a job (D-28). Coordinates highlight, routes draw, clicks
fill sector arguments (D-46's click half). The gateway stopped reading
`EMPIRE_SERVER_HOST`/`PORT`; every game resolves through Rails. Volume
snapshots were dropped as unneeded (D-38). The Docker socket proxy (allowing
containers and info only) and the Docker CLI were deployed to production.
(Phases V, Y, AA.)

### 2026-09-12 — Many games, game creation, admin, manual, help, endings

`Game` gained connection details and the gateway resolves each game's server
through Rails (D-5). `GameOptions`, `ScheduleRenderer`, `ContainerManager`,
`GameOrchestrator` and the reconciler (D-19, D-20). An admin flag and `/admin`
with 404 for non-admins; the `passwd` field removed in the decoder;
`mission_control-jobs` mounted; schedule editing (D-13, D-49). Reservations,
reminder mail, start job and countdown (D-26). The manual generated from `.t`
sources with overlays (D-44). Command help generated from `empmod.c` (D-45).
Ending rules and `finish!` (D-30). (Phases R, S, T, U, W, X, Z.)

### 2026-09-10 — Roadmap for multi-game, help, history and communication written

`working/ROADMAP.md` planned phases R onward.

### 2026-09-02 — Callers wait for a busy session instead of being refused

`Session#run` and `#send_line` wait their turn on a condition variable,
replacing an instant refusal. A synchronous read claims the reply slot
atomically with sending (D-8). The map and nation panes load one at a time.
(Phase Q follow-up.)

### 2026-08-24 — Map and nation on the page; sanctuary tracked; play-page shell

Three-tier map composite and live map page; sanctuary refusal detected before
`map` runs; `broke_sanctuary_at`; nation summary and unit roster; the play
page as a fixed shell with panes refreshed after output, not on a timer (D-18,
D-21's prompt behavior). (Phases M, N, O, P, Q.)

### 2026-08-23 — xdump decoder, map parser, scrollback, free rename

The generic decoder (D-16), the map grid parser, scrollback per country
(D-37), and one free rename behind a flag (D-27). (Phases I, J, K, L.)

### 2026-08-22 — Game setup over the protocol; deployed; claiming

`GameSetup` rotates the deity password and creates countries with `add` and
`newcap`, replacing PLAN's `execute newcap_script`, which can't work because
`execute` makes the client read the file (D-22). Output of password-bearing
commands is discarded rather than redacted (D-12). Deployed to the Hetzner VM
with one Kamal accessory, `empire-alpha`. `empdump` turned out unable to run
while the server holds its locks, so the update hook only archives (D-38).
Claiming a country, server first, with `SKIP LOCKED` (D-24). The trace found
and fixed a bug where answering a question cleared the discard. (Phases F, G,
H.)

### 2026-08-21 — Gateway and a playable page

The gateway as plain Ruby with its two HTTP APIs (D-3, D-4). Departures from
PLAN's API: no separate admin endpoint (deity sessions use the ordinary one),
no `/state` endpoint, lines carry decoded runs. Login turned out to be by
name only, making the name a credential and adding `change` to the
interceptions (D-11). BLITZ made per game and always stated (D-21). Rails
models and the transcript play page. Decided: the Empire image is public on
ghcr.io (D-39); one game to start. (Phases C, D, E.)

### 2026-08-16 — PLAN.md written; Rails app scaffolded

The architecture: three processes, sessions kept open, fog of war from
Empire, generated Empire passwords, pausing by schedule (D-1, D-2, D-6, D-10,
D-15, D-29). Rails app scaffolded and deployed behind Cloudflare in the days
after.
