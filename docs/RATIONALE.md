# Playempire — rationale

Why each current choice in `ONTOLOGY.md` was made, what else was considered,
and what evidence there is. Current state only; how choices changed over time
is in `ARCHITECTURE_LOG.md`.

Each decision is **Decided** (Jamie's), **Proposed** (Claude's, waiting for
review), or **Decided, unbuilt**. "Checked" evidence is a check recorded at
the time against a running Empire 4.4.1 server; "Read" evidence is from the
C source (`~/Projects/empserver-docker`).

---

## Architecture and boundaries

### D-1 Three processes; Rails never speaks Empire's protocol or touches its data — *Decided*
- **Alternatives:** Rails as the Empire client directly; Rails reading the data files.
- **Why:** Empire allows one playing connection per country, commands stop mid-way to ask questions, and sessions receive unsolicited messages and time out. None of that fits a request/response web process. The data files are binary with no cross-process locking, so only the server may touch them (G-3).
- **Evidence:** Checked 2026-08-16: a second connection is refused with `country in use`.
- **Allowed by Jamie [D]:** Rails may read Empire's data from a backup archive, which is a copy the server has finished with. The code that reads it is our own (D-2).

### D-2 The process boundary is the licensing line — *Decided*
- **Alternatives:** porting Empire logic or structs into Ruby.
- **Why:** Empire is GPLv3. Separate programs talking over a documented socket protocol are separate works; copying `include/*.h` layouts or `src/lib/update/` logic into Ruby wouldn't be. Reading the schema at runtime from `xdump meta` (D-16) keeps Rails from transcribing Empire's struct layouts. Not legal advice; get a real opinion before money is involved.
- **Kept out of this repository [D]:** everything taken from Empire's files. The list of commands (D-45), the manual pages (D-44), the ship types (D-84), the sector types (D-94) and the questions Empire asks (D-47) are made when the app is built, by `bin/rails empire_files:generate` (`EmpireFiles`), and git ignores them (R-174). It fetches one commit of the public empserver-docker repository: the one in `GameContainers::Docker::PRODUCTION_IMAGE`, so they can't describe a different server from the one players reach. `bin/setup`, each CI job that boots the app, and the Dockerfile run it. CI and deploys therefore fail while GitHub is down, which Jamie accepts; both already need GitHub. The built Docker image does contain the files, each with its license, so that image stays private or is given out on those terms.
- **In this repository:** `spec/fixtures/empire/`, what a running Empire printed when specs were recorded. It is mostly the state of small test games. The tables and text that are Empire's own (type tables, headlines, `version`) are made up there instead, in the same layout, and aren't recorded. What remains of Empire's wording is column headings, short messages, a few type names, and a few headlines in `replies/`. Whether a program's output is under its license is a question for the real opinion. `public/gpl-3.0.txt` is the license itself.
- **Written here from reading Empire's source:** the sector, item and subject names; the patterns in `EmpireCommands::PromptTranslator`, which have to hold enough of each question's wording to recognize it; and the route code in `app/javascript/` (`empire_directions.js`, `sea_route.js`), which follows Empire's rules about what may enter a sector; the search in `sea_route.js` is an ordinary breadth-first one, not Empire's. Whether any of that counts as derived from Empire is a question for the real opinion.
- **What browsers are sent:** the manual pages, each with the copyright and license notice (`manual/_license`), and the usage line of each command. The notice links the license at `/gpl-3.0.txt`, a copy of Empire's `COPYING`, because a recipient is owed one. The GPL's terms apply to handing out copies, which running a server doesn't do but sending a page does.
- **No script adapted from Empire's code is sent to browsers [D]:** the GPL covers a combined work as a whole, so one such script could be argued to reach every script that imports it. That is why the page has no mobility estimate (D-48).

### D-3 The gateway is plain Ruby, same image, its own Kamal role — *Decided*
- **Alternatives:** a Rails process; a separate language; living under `lib/`.
- **Why:** it ships and deploys together with the Rails code it talks to; sessions are IO-bound so threads are fine; outside `lib/` keeps Zeitwerk from loading it into the web process. Its Puma reads no config file (`config_files: ["-"]`), so the app's `config/puma.rb` (which starts Solid Queue) never runs there.

### D-4 Rails ↔ gateway is HTTP + JSON both ways, with a shared secret — *Decided*
- **Alternatives:** Redis or Action Cable between them; one batch per line.
- **Why:** inspectable with `curl`, no new datastore. One post per command, at the prompt that ends it, is one Turbo append per command; flashes and informs go immediately because waiting for a prompt would defeat live delivery (G-4). Lines arrive with highlighting already decoded, so Rails never knows about shift-out bytes.

### D-5 Rails owns the map from game name to Empire server; the gateway asks and caches — *Decided*
- **Alternatives:** gateway environment variables per game; the gateway reading Postgres.
- **Why:** adding a game needs no gateway restart, and the gateway stays out of the database. The cache is dropped on a failed connect so a moved container is found again.

## Sessions

### D-6 Player sessions stay open; Empire's presence commands are answered by the gateway — *Decided*
- **Alternatives:** open a session per action and close it after ~120 s of silence.
- **Why:** flashes and informs only arrive while connected, and live arrival is the point (G-4). Holding sessions open makes Empire's `players` and `country` report everyone as permanently online, so those two are intercepted. `m_m_p_d` and `max_idle` are set to 1440 so Empire's own daily limit and idle timeout don't apply; a keepalive covers the idle timeout anyway.

### D-7 A second open returns the existing session; nothing is evicted automatically — *Decided*
- **Why:** Empire refuses a second connection anyway, and two browser tabs must never knock a player off. Empire's `kill` exists for a deliberate takeover; it isn't offered.

### D-8 One line in flight per session; other callers wait their turn — *Decided*
- **Alternatives:** refuse a second caller at once; one session per caller.
- **Why:** a line sent while a command runs is read as the answer to a question it hasn't asked yet. Waiting (bounded by `wait_timeout`) lets the player's own commands and the map/nation reads share one session. A synchronous read waits for a real command prompt, because sending it at someone else's question gets it read as their answer; when a question is open it's told so at once (423), since only the player can close it.
- **Evidence:** Checked 2026-09-02: five overlapping rounds of a command, a map read and a nation read, with no refusals and no misrouted output.

### D-9 One user of a game's deity session at a time, under a lock row with an expiry — *Decided*
- **Alternatives:** one permanent deity session per game, kept open for the game's life; one per use with no lock (the registry hands a second caller the open session, so one could close it under another). For the lock: a Postgres advisory lock; a lease in the gateway; an advisory lock on a separate unpooled connection.
- **Why:** each caller opens the deity session and closes it when done, so a per-game lock taken before opening and released after closing keeps them apart. The lock is two columns on `games` changed by single conditional UPDATEs, because production reaches the database through a pooler in transaction mode, where a session-level advisory lock can be released on a different backend than took it, and a transaction-level one would hold a pooled connection, and a transaction, open across gateway calls of up to a minute. The expiry bounds how long a crashed holder blocks the game; release clears it, so an expiry in the past is an anomaly the admin dashboard shows. Each caller opening its own session, rather than one kept open, is D-75.

### D-75 Each use of the deity session logs in and out; none is kept open — *Decided*
- **Alternatives:** one deity session per game, kept open for the game's life, with every caller taking turns on it.
- **Why:** nothing has to notice a dead session and log in again after the gateway, the game's container or the connection restarts, and a fault there can't leave jobs quietly failing. Callers take turns under the D-9 lock either way, so a kept session would make nothing faster for players; it would save only the logins: for **refresh status** about one per update and one an hour per running game (D-28), and one per turn each for the world snapshot and the `last_standing` check.

## Secrets

### D-10 Rails owns identity; each country's Empire password is generated and never shown — *Decided*
- **Alternatives:** players choose Empire passwords; reuse the site password.
- **Why:** Empire stores passwords in plain text and compares them with `strcmp` (G-1). Each country gets a `Country::EMPIRE_PASSWORD_LENGTH`-character random password, encrypted at rest and sent only by the gateway. The deity password compiled into every Empire server (`peter`) is replaced first thing at setup, and the replacement is stored before it's sent, so a lost reply leaves Rails holding what the server accepted.
- **Evidence:** Checked 2026-08-22: six countries logging in with stored passwords; the compiled-in deity password refused afterwards.

### D-11 Countries log in by name, so the name is a credential — *Decided*
- **Why:** Empire's `coun` looks a country up by exact name and has no path that takes a number. So the name must fit Empire's 19 characters, be unique in the game, not be `POGO` (Empire checks against the deity too), and only change through Rails: `change` is intercepted, and renames go server first, then row (D-24).
- **Evidence:** Checked 2026-08-21: `coun 1` fails with "country 1 does not exist".

### D-12 Output that may carry a password is thrown away, not redacted — *Decided*
- **Alternatives:** redact the password in the output; Empire's own journal.
- **Why:** redacting needs the exact wording, which is the server's to change. Empire's `keep_journal` writes every input line, passwords included, so it stays 0. The gateway's own trace redacts the three lines it composes with a password in a known position and withholds answers it can't recognise. The Empire server's log lines are redacted in Vector, not at the source, so the fix reaches games already created without a new game image; `server.log` in the game's volume still holds them, beside the country file that holds every password anyway.
- **Evidence:** Checked 2026-08-22: a traced handshake, a silenced `edit` and an `add`; none of the three secrets found in the log.

### D-13 The password column is removed in the gateway's decoder — *Decided*
- **Alternatives:** remove it in the view; trust callers.
- **Why:** if it never reaches a Rails object, no view, log line or error report can print it. Deity tables reach Rails only through the decoded `/nations`, `/relations` and `/world` endpoints.

### D-14 Redirection, pipes and client-side file reads are refused — *Decided*
- **Why:** `C_REDIR`, `C_PIPE` and `C_EXECUTE` ask the *client* to write a file, run a shell command, or read a file. On the gateway that would be a file write, a shell, or a read of the game volume and the shared secret. `>` and `|` are refused only at a command prompt and only where a word starts with one outside quotes, because that is the only place Empire reads them (`parse()` in src/lib/gen/parse.c): `census * > out` redirects, while the condition `?min>50` and a telegram's text don't. If the screen ever misjudges a line, the server's redirect or pipe request is still refused with an interrupt.

## Fog of war and data

### D-15 Fog of war comes from Empire, per session — *Decided*
- **Why:** `xdump` filters by who asks: the same window gave 2 records as the owning country and 39 as the deity. So player views come only from the player's own session, and deity data only feeds admin pages, jobs, finished-game history, and the game clock's turn and next update, which Empire shows every country alike (G-2). Writing visibility rules in Ruby would be writing a cheat.
- **Evidence:** Checked 2026-08-16 (the 2-vs-39 window).

### D-16 One generic `xdump` decoder, driven by `xdump meta` — *Decided*
- **Why:** 51 tables, one piece of code. A table is a symbol table if its own layout is exactly an int then a string; that test lets one decoder turn `nat.stat` into a name and leave `sect.des` as an id. A player's records omit deity-only fields, so the decoder detects which shape it got.
- **Evidence:** Checked 2026-08-23: all 1024 sectors of the dev world decoded; a deity `map` window and `xdump sect` of the same window agree on all 59 sectors.

### D-17 Command output is never parsed to learn game state — *Decided*
- **Why:** Empire's commands are actions whose results can be read from the tables afterwards. The only server text the app matches to act on is a few fixed lines: the sanctuary-break confirmation, `edit`'s usage line on a refused rename, and the sanctuary refusal of `xdump`/`map`. Each is specific to 4.4.1, which is pinned.
- **Decorating output is allowed.** Turning sector coordinates in the output into links (the **linked coordinates** rule) matches text only to change how it's shown, and so does the warnings pane showing `starvation`'s report only when it has a "will starve" line, and the budget pane laying `budget`'s rows out for the sidebar. The app learns nothing from the match and stores nothing, so a coordinate it misreads costs a wrong highlight, not wrong state.

### D-18 The map is three tiers composited in the gateway, and never polled on a timer — *Decided*
- **Why:** ownership is narrower than knowledge, and explored-but-unowned terrain exists only in Empire's `map` and `bmap` memory. Running `map` writes that memory to disk, so reads happen on demand, limited per country, and the panes reload one at a time after output lands, throttled by `paneReloadInterval` (G-4 without hammering the server).
- **Retrying a failed first load isn't polling.** A pane that has never loaded tries again after a growing wait, at most `PANE_RETRY_LIMIT` times, and then waits for the next command's refresh. That is recovery from a failure, bounded, not a timer that keeps a working pane fresh.
- **Retrying a refused refresh isn't polling either.** A refresh the pane's rate limit refuses answers 429 with `Retry-After`, not the 204 that means "nothing new", so the page reads that pane again after the wait, at most `PANE_REFUSED_LIMIT` times in a row, rather than showing the state from before the command until the next output.
- **Fewer reads to refuse.** A page in a hidden tab skips its pane refreshes and catches up once when shown, so two open play pages don't split one country's reads between them. The prompt is broadcast before the output, so a page whose command asked a question doesn't spend reads that would only be refused.

## Games

### D-19 One options object renders the container environment, fairland's arguments, the econfig and the `Game` row — *Decided*
- **Why:** the row, the container's environment, fairland's arguments and the econfig have to agree on the world (R-19), and rendering them from one object is what keeps them from drifting. The update interval is stored on the row too, so a page can say how often a game updates in real time without reading its schedule from the container. An odd width or height is refused here, for admins and players alike, because Empire's `econfig-spec.h` says both must be even.

### D-20 The app creates game containers itself, in production and development — *Decided*
- **Alternatives:** Kamal accessories, one per game, declared in `config/deploy.yml`; a static set of slots reused by wiping volumes; the web role reaching Docker itself, through a socket proxy that filters by API section.
- **Why, created by the app:** Kamal accessories are fixed in YAML and booted by hand (`kamal accessory boot`); `kamal deploy` never touches them. That's fine for one long-running game and wrong for creating games from a browser (G-8). Containers are labeled `empire.game_id`, limited in memory and CPU, restart unless stopped, and are matched to rows by the reconciler.
- **Why one process has Docker:** the socket is root to whoever holds it. Only the game-containers service (`bin/game-containers`, its own Kamal role from the app image, loading no Rails) mounts it. Rails asks it over HTTP with a secret only the web role shares (`ContainerManager`), and each request names a game by its id and carries only data. `GameContainers::Docker` builds every container's settings itself, so a caller can't choose an image, command, mount, network or capability, reach a container that isn't a game's, or read any container's environment; the service checks each input (only short `EMPIRE_*` variables, a few named text files, four whole numbers for fairland) before Docker sees it. A socket proxy in front of the web role filters by Docker API section, not by what a request asks for, so whoever controlled the web process could create a container mounting the host's filesystem, which is root on the host. A compromised web process can still create, stop and destroy games and read their archives, which the admin pages need; it already holds the database keys. The service itself takes no capabilities and no new privileges, and runs as the image's unprivileged user in the socket's group.
- **Why game containers have a network of their own:** in production they join `playempire-games`, which the gateway also joins and nothing else does. A game container must not share the `kamal` network with Rails or the game-containers service: code running inside one (say, through a memory bug in `emp_server`) would be one connection away from them. The network is created `--internal`, so a game container has no route to the internet or another network, and with `com.docker.network.bridge.inhibit_ipv4`, so the host has no address on its bridge. Without the second, the host answers on the bridge's gateway address and its SSH port is reachable from a game container (checked on the production host, Docker 29.7.2, 2026-10-18). A game container needs neither the host nor the internet. The other layouts considered were Rails and its Docker access on a network only the web role joins, which still leaves game containers able to reach Rails' internal endpoints and kamal-proxy, and game containers on no shared network with the gateway connecting through the host, which would publish 6665 on a host address and depend on the host's firewall rules.
- **Why every container runs unprivileged:** the image runs as its own `empire` user, and `SECURITY_OPTIONS` drops every Linux capability, blocks gaining privileges, makes the filesystem read-only outside the volumes, caps the number of processes and turns off core dumps. The server needs none of what that takes away. Directories a new named volume is mounted on are owned by `empire` in the image, because a new volume takes the owner of its mount point; that is why the helpers mount at `/volume`.
- **Why the game image has no shell:** it is built on an empty base and holds only Empire's programs and the C libraries they load, so code that took over the server has no shell or tools to turn to. Empire runs its pre-update hook with `system()`, which always starts `/bin/sh`, so the image's `/bin/sh` is the backup program itself and accepts only the command that runs it. The alternative was patching Empire's one `system()` call to run the hook directly, which would be a local change to the vendored C (G-3). A world is built by running `files -f` and `fairland` directly in short-lived containers. The helpers that write and read files in a game's volumes need a shell, so they run a separate tools image, with no network and one volume.
- **Why config lives on a named volume:** a short-lived container fills it, rather than the service bind-mounting a directory, because a path inside the service's own container doesn't exist on the host. Having the image render econfig and schedule from environment variables at start would change the image and still leave the admin's schedule edits nowhere to go.
- **Why the images are pulled at deploy:** both are public on ghcr.io (D-39), and the pre-app-boot hook pulls them onto the host on every deploy, so creating a game never waits on a pull.
- **What a game container can still reach:** the gateway's API, which needs `EMPIRE_GATEWAY_SECRET`, and other games' port 6665, which offers only Empire's login.

### D-21 BLITZ is chosen per game and always written out — *Decided*
- **Why:** BLITZ does four unrelated things: BTUs never run out, everyone sees who's online, a `sanc` command appears, and renames are free. It's fixed for a game's life (econfig is read only at startup). Leaving it out isn't neutral: Empire compiles it in as on. The BTU count beside the Send button shows in a blitz too: Jamie wanted it there while playing one, though a blitz refills BTUs rather than refusing a command.

### D-71 Whether a game uses food is chosen per game, recorded on the game, and always written out — *Decided*
- **What:** `Game#uses_food?`, read from the game's `settings` (D-72), set when the game is created and fixed for its life, renders into the econfig as `NOFOOD 0` (uses food) or `NOFOOD 1`. The game row, not Empire's reply to `starvation`, decides whether anything about starvation shows: the starvation read, the Warnings pane's starvation section and the map's Food layer.
- **Why:** Empire's compiled-in default is NOFOOD on, so a game that leaves it out doesn't use food: people don't eat, nobody starves, and births aren't held back by food. Every game here ran that way without anyone choosing it. Like BLITZ (D-21), leaving it out isn't neutral, so it's always written. Keeping it on the row means the app knows without asking Empire, and stops matching Empire's "No food is required in this game" reply.
- **Default:** off (the game doesn't use food), which is how every earlier game was created; a game whose `settings` has no `uses_food` key gets the same.

### D-72 Settings that change how a game plays live in one free-form JSON column — *Decided*
- **What:** `Game#settings` (jsonb, an object) holds per-game settings such as `uses_food`. Each has a reader on `Game` that names its key and its default, so a game created before a setting existed reads as that default and needs no migration.
- **Why:** In the Empire games of the '90s and '00s the deity often changed the code and the config for each game, so games differed from one another, sometimes in new ways. The app stays able to vary a game's configuration that way. It doesn't vary the server's code: every game runs the same unmodified Empire (G-3), and changing that would be a decision of its own. Most such settings will be booleans and small numbers, and a column per setting would mean a migration for each one.
- **Alternatives:** a boolean or integer column per setting, which is what BLITZ and the world size use (D-21, D-19). They stay columns; nothing yet calls for moving them.

### D-22 Setup creates every country from fairland's plan and proves each can log in — *Decided*
- **Alternatives:** run fairland's `newcap_script` through `execute`; repair partial setups.
- **Why:** `execute` makes the client read the file, and the script carries placeholder passwords. Fairland's capital choices exist only in that script, so Rails reads it from the game's data volume when the game is created, stores the coordinates as `planned_capitals`, and setup issues `add` and `newcap` with its own passwords. Reading it once, through the game's own volume, is what lets one gateway serve any number of games; a count other than the game's number of countries means the world isn't the one the options describe, and provisioning stops there. A country that can't log in is worse than none, so setup checks every one. There's no repair: a game nobody has joined has nothing worth saving, so a failure means rebuilding the world.

### D-23 A game's start is its schedule's first update — *Decided*
- **Why:** Empire's schedule takes absolute times and repeats after them, so "starts Saturday 20:00" is a schedule line, and `starts_at` comes from the same option so they can't drift. Before the first update the world is frozen; players can still log in and look. In a game with hours of play (D-91) the first update is the first of the day's update times after the start.

### D-24 Players don't choose their country — *Decided*
- **Alternatives:** a list to pick from.
- **Why:** fairland makes every starting position equal; choosing would undo that and start a race. The lowest unclaimed country is taken. The server is renamed first, the new name proven by logging in, and only then is the row written, so a failure leaves the country unclaimed rather than owned and unplayable. `SKIP LOCKED` sends two simultaneous claimers to two different countries.

### D-26 Reservations are separate from countries; one reminder each — *Decided*
- **Alternatives:** claim a country at reservation time.
- **Why:** a reservation needs no live server. One reminder at a per-game offset, because Brevo's free tier is 300 mails a day (as of 2026-09-10; the Brevo dashboard is authoritative), and `reminded_at` makes a retried job send nothing twice. Creating the container and countries at the start time instead is ruled out by D-76.

### D-76 A game gets its container and world when it is created, not at its start time — *Decided*
- **Alternatives:** create nothing until the start time, then build a world sized to the reservations.
- **Why:** a setup failure shows up when the admin creates the game, with time to fix it, rather than at the start time with players waiting. A world with more empty countries than expected is accepted as how a game goes.
- **Evidence:** `docker stats` on the production host, 2026-10-31: an idle game container (`playempire-game-4`) used 2.5 MiB of its `GameContainers::Docker::MEMORY_LIMIT`, so holding one for a pending game costs little.

### D-27 One free rename, behind a flag — *Decided*
- **Why:** a regretted name gets one do-over through the free deity path. A second rename would need Empire's costed path, which isn't tracked. The flag is off; whether to offer it is undecided.

### D-28 The turn and next update are cached on the game by a job — *Decided*
- **Why:** no page render may wait on Empire. The turn and next update change only when an update runs or the schedule is edited, and the next update's time is known, so the job reads a game once that time comes rather than every minute: each read is a deity login, which the game's server logs (D-75). An hourly read of every game catches what the app can't foresee.

### D-29 Games pause by spacing out updates, never by freezing the container — *Decided*
- **Alternatives:** `docker pause`; `game_hours`.
- **Why:** Empire derives the length of a time unit from the gap to the next update, so a distant update slows everything on its own. A frozen server silently skips any update more than 60 seconds late and drops every session. `game_hours` would also refuse the site's own reads and needs a restart to change, so it's left empty, even for a game with hours of play (D-91).
- **Evidence:** Read `src/server/update.c` (the "Missed the update!" branch).

### D-30 Endings are chosen when the game is created and recorded when they happen — *Decided*
- **Why:** Empire has no victory, draw or timeout logic (read 2026-09-10: none in `src/`). Three rules: scheduled end, last country holding sectors, or an admin's word. A game nobody plays ends under any of them (D-90). Finishing writes when, which rule, and the standings together, then stops the container (`GameContainerStopJob`). Nothing reads a finished game's world: backups, snapshots, status refreshes and ending checks run only for running games. A running container would keep advancing turns away from the final standings and the last backup, and keep its memory. The volumes stay until an admin destroys the game, and an admin can start the container again to look at the world; the game stays finished.

### D-31 Endings are evaluated once per update interval — *Decided*
- **Alternatives:** run the job at the default update pace (a faster game is checked less than once per update); evaluate right after each world snapshot (ties two jobs together).
- **Why:** nothing about an ending changes between updates. The job runs every minute, the shortest update interval a game can have. A scheduled ending needs only the clock; `last_standing` reads the world only when the turn has moved past `ending_checked_turn`.

### D-32 `stopped` means the admin stopped the container — *Decided*
- **Alternatives:** leave the status alone and let the container's state say it; work out the status to return to from `set_up_at` and `starts_at`.
- **Why:** so the status matches the container and the reconciler doesn't report a deliberate stop as drift. The status before the stop is stored (`status_before_stop`) because a set-up game whose start time has passed may be either running or still waiting for `GameStartJob`, and nothing else on the row tells them apart.

### D-33 A finished game's page is public and shows standings; a sole first place is a win — *Decided*
- **Why:** history is public after the finish (D-36), and Empire names no winner, so countries are ranked by sectors owned at the final snapshot under the plain heading "Standings". A player's record counts a game as won when their country is alone at the top of those standings; a shared top place is nobody's win.
- **Left open:** the app doesn't decide a winner while a game runs. Other ways to win, such as every other country having lost its capital with no way to build another, or a surrender option, may come later.

### D-82 Each player is mailed when a game finishes, with the final standings — *Decided*
- **Alternatives:** work out the stats when the mail is sent, from the latest saved snapshot, and leave `standings` as sector counts only.
- **Why:** a finished game needs a close that reaches players who aren't watching the page, and the table of every country's final stats gives them something to compare. The stats are recorded once, in `standings`, from the finishing read, so the mail and any later page show the same numbers, and they come from the final turn rather than a snapshot that may trail it. When the live read fails the latest snapshot stands in. Players are known by display name in the mail, as on the finished page (D-69). One mail per player per game stays well inside Brevo's free-tier cap (300 a day as recorded in CLAUDE.md § Third-Party Services on 2026-11-25; Brevo's dashboard is authoritative), though a full 99-country game would use a third of a day's allowance.
- **Left open:** the finished page still shows sector counts only; the richer table could be shown there too. There is no opt-out.

### D-55 Destroying a game deletes its whole record, and is meant to be rare — *Decided*
- **Alternatives:** refuse to destroy a game with history; keep the history rows with no game; soft-delete the game.
- **Why:** finishing is how a game normally ends, and a finished game keeps everything for its page and the forums. Destroy is for a game that should leave no trace, so every association on `Game` is deleted with it, and the admin types the game's name before the button works. Reports are the exception: they are kept with no game, because a report outlives the text it flags (D-41). The row goes first and `GameContainerRemovalJob` then removes the container and its named volumes, so a Docker failure is retried and never leaves a row pointing at nothing. `ContainerManager#remove_volumes` accepts only an app-created game container's name, so a bug can't remove any other volume on the host. `GameBackupRemovalJob` deletes the archives in R2, which hold every country's password, and refuses a game that still has a row. Destroy is an admin page action only; no API should offer it.
- **Cached animations are left to the admin:** a deleted animation can stay in Cloudflare's cache for as long as its header allows, a year (`config/storage.yml`). Its address has a long random part, so only someone who has seen it can open it, and destroying a game because of what an animation shows should be rarer still. So the page says how to purge the cache, and the app holds no Cloudflare token to do it. Copies in people's browsers can't be recalled either way.

### D-85 Players create games, within caps — *Decided*
- **What:** any signed-in player can create a game from `/games/new`, with the admin form's choices inside `PlayerGameCreation::BOUNDS`. Each player may have `users.max_pending_or_running_games` games they created pending or running at once (default 2), changed per player from the console; a slot frees when one of them finishes or is stopped. The creator can end their own game, pending or running, from its page, and gets no admin power over it. A site-wide cap, `Game::MAX_PENDING_OR_RUNNING_GAMES`, limits how many games are pending or running at all.
- **Decided by Jamie [D]:** the per-player cap of 2 in a column; worlds at most 128×128, their sides of any two lengths within a factor of 2 of each other; the land each country gets chosen when the game is created, with advice on the form (D-86); updates at least 10 minutes apart; at most 20 countries; new game names checked against the moderation lists, refusing a listed word at the start of any part of the name; names 4 to 30 characters long; a list of reserved names (`Game::RESERVED_NAMES`) so no game can pass for an official one or a page of the site, or make a naive player think it is special; the creator can end their game; the creator gets no admin powers, because they usually play in it and any deity view would break fog of war (G-2); a site-wide cap; memory limits on game containers; a player must choose a start, at least `PlayerGameCreation::EARLIEST_START` (10 minutes) away, refused in the browser and on the server; both forms' start loading an hour ahead, rounded up to 10 minutes, and the end field's fill on focus rounding to 10 minutes too; text under the start field saying how far off it is, rewritten each minute, in minutes up to two hours; `START_CLOCK_SLACK` of 15 seconds taken off the minimum on the server, so a start the browser accepted isn't refused because the browser's clock runs a little fast or the minute turned while the request travelled; a reminder 4 hours before the start by default, and a mail to every player who reserved when the game starts.
- **Proposed by Claude [P]:** pending games count toward both caps, since a pending game's container is built when it is created (D-76); a site cap of 20; at most `Game::PLAYER_CREATIONS_PER_DAY` (5) creations per player in 24 hours; comparing reserved names with hyphens and digits removed, so `sys-admin` and `admin2` count, while a name that only contains one (`winter-empire`) is allowed; width and height at least 16; updates at most a week apart; ETUs per update 1 to 1,000 and BTUs 1 to 10,000, so nothing absurd reaches econfig; a start at most 30 days off, since a pending game holds a slot and a container; keeping the 64 MB memory limit; the start text using hours under 72 and days after that, each rounded down.
- **Why a lock:** the three cap checks and the create run in one transaction holding a Postgres advisory lock, so two requests can't both read a count under a cap. It is `pg_advisory_xact_lock`, released with the transaction, because production reaches Neon through a pooler that can release a session-level lock on another connection.
- **Why ending a pending game is safe:** a pending game may still be provisioning or being set up. Each of those steps reads the row again before it acts, stops on a finished game and stops any container it made, so an ended game is never left running or set running again (R-149).
- **Why ending a pending game mails its reservations:** those players were promised a reminder and a mail when the game starts, and both are skipped once it's ended, so without this one they would wait for a game that never comes. At most one mail per seat, so 20 for a player's game, against Brevo's daily cap (D-82).
- **Why a name is checked for how its words begin:** messages mask whole words only, so an innocent longer word isn't masked. Game, ship and display names are shown to everyone and refused rather than masked, and matching whole words would let `badword2` through. The cost is that a short listed word also refuses innocent names that begin with it, which only means choosing another name. It isn't meant to catch everything: a word with letters joined in front of it, or a changed letter, gets through, and an admin can change a display name or end a game.
- **Why the site cap is 20:** memory doesn't set it. What grows with each game is the work Rails does every minute (`GameStatusRefreshJob`, `GameEvaluationJob` and `WorldSnapshotCaptureJob`, each opening the game's deity session through the gateway, on Puma's 10 threads) and backup storage, which for a 128×128 world is roughly 8× a 64×32 one's. 20 keeps that modest. Lower it if jobs start falling behind on the admin dashboard; raise it if they stay quiet. It is a constant, so it changes with a deploy, which suits something that should change rarely.
- **Why the memory limit stays at 64 MB:** a Docker memory limit is a ceiling, not a reservation, so a game using 15 MB under a 64 MB limit takes 15 MB from the VM, and a lower limit saves nothing. It would only make it likelier that a busy game is killed mid-update. A limit in kilobytes isn't possible: Docker refuses anything under 6 MB, and `emp_server` and its libraries need about 2 MB before any world. Measured in development on 2026-12-21, the largest world a player can create (128×128, 20 countries, freshly set up, no one playing) peaked at 6.1 MB for `emp_server` and 6.6 MB for the container over 10 updates; a late, busy game adds its ships, planes and units, estimated at a few MB more. The limit is about ten times that.
- **Alternatives:** an admin approving each game, which keeps Jamie in the loop for every one; a cap on running games only, which would let one player hold many containers with games scheduled far ahead.
- **Limits:** an abandoned game holds its slot and a container until it ends for being idle (D-90).

### D-86 A game's creator chooses how much land each country gets — *Decided*
- **What:** `sectors_per_country`, on both new-game forms, is the land in each country's share of the world: its home island and its share of the small unowned islands (D-95). The rest is sea. The form says what the choice means at that world size and number of countries, and a player can't choose more than fairland can place (**choose land**).
- **Decided by Jamie [D]:** the number is an option when a game is created, and the form gives advice about it, covering land too cramped to play on and land that leaves no sea worth fighting over, which depends on the world's size; sliders for the number of countries, width, height and sectors per country, the countries slider setting the size to a recommended one as it moves, and the size free to change afterward; the countries slider leaving the sectors per country alone; the advice saying whether neighbors can be bridged or are in fortress range; 6 countries by default, in a world of the size recommended for them.
- **Proposed by Claude [P]:** recommending the size that leaves 6 sectors of sea between neighbors, too wide to bridge and out of fortress range, twice as wide as high (72×36 for the default 6 countries); a sectors slider that stops at 200, since one reaching 1,000 would be too coarse; a number box beside each slider, for exact values and the keyboard; counting land only, since adding sea is what a bigger world does; a default of 34, the 30-sector home island and two 2-sector islands every game had; 10 to 1,000 on the player's form; where the advice changes from cramped to small to roomy to large (20, 26 and 70 sectors of home island that aren't mountains) and from bridgeable to narrow to open to wide seas (2.5, 5 and 12 sectors); telling an admin about land that won't fit without refusing it, as none of the player's bounds apply to them.
- **Why these sizes of country:** about twenty kinds of sector make up a full economy, from the capital, mines and factories to the harbor, airfield and headquarters, so a home island with under 20 usable sectors can't have one of each.
- **Why these widths of sea:** a bridge span needs land beside it on either shore, so two sectors of sea can be bridged and three can't (`BRIDGETOWERS` is off, Empire's default). A fortress fires about 3 sectors at technology 0, 5 at 150 and 6 at 325 (`fortrange` in `src/lib/subs/landgun.c`), and firing across n sectors of sea takes a range of n + 1. A fractional range is rounded up or down at random for each shot, so some shots carry before all do: across two sectors from the start (all from technology 10), three from 10 (all from 63), four from 63 (all from 150), five from 150 (all from 325), and six from 325 (all from 850), which is out of range in practice.
- **Why a limit on land:** when the land doesn't fit, fairland tries ten times and gives up, and the game never finishes setting up. The limit isn't a fixed share of the world, because every island needs a strip of sea around it and small islands have more shore for their size: 10 countries on a 64×32 world can have 42% land, and 20 on a 128×128 one 58%.
- **Evidence:** fairland was run over 29,000 times on 2026-12-21, on worlds from 16×16 to 128×128 with 1 to 20 countries. The last 7,540 runs were exactly at the limit and none failed. The estimate of the sea between countries was within a sector or so of the average on most of those worlds. At the recommended sizes, for 2 to 20 countries with 15, 34 or 100 sectors each, every world was built and neighbors averaged 5 to 8 sectors of sea. fairland never puts two home islands closer than two sectors, so countries are never joined by land, however much of it there is. A world taller than it is wide holds less, because Empire counts columns by twos and a 32×64 world is really a narrow strip.
- **Alternatives:** a choice of named sizes (small, medium, large), which hides the number the limit is about; a fixed share of the world as the limit, which is wrong for either crowded or roomy worlds.

### D-95 A game's creator shapes the land: mountains, coasts and small islands — *Decided*
- **What:** `mountain_percent`, `coast_percent`, `islands_per_country` and `island_size`, on both new-game forms (**choose land**), passed to fairland.
- **Decided by Jamie [D]:** mountains in new games, chosen when a game is created on a slider from 0% to 30%, 10% by default; how jagged coasts are, and the number and size of small islands, chosen there too.
- **Proposed by Claude [P]:** coasts from 0% to 50% jagged, and 0 to 6 small islands of 1 to 10 sectors, with every game's earlier values as defaults (10%, 2 and 2); the small islands coming out of each country's sectors, so the number beside "Sectors per country" stays all the land there is; a home island of at least 6 sectors; not offering fairland's least distance between home islands, since it spreads capitals as far apart as it can anyway, nor letting islands merge, which blurs what each country starts with, nor its random seed.
- **Why the form can give the exact number of mountains:** fairland makes that percentage of each island's sectors mountains, rounding down, and every home island is the same size. The mountains are an island's highest land, which would otherwise hold the most iron and uranium; mountains have neither, but keep the gold.
- **Why coasts stop at 50%:** at the most land the form allows, worlds with coasts 100% jagged mostly failed to build, and at 60% one now and then did.
- **Why small islands lower the limit on land:** each needs shore around it however few sectors it has, so many tiny ones on a crowded world made fairland fail. Counting each as at least 4 sectors stopped that.
- **Evidence:** fairland was run at exactly the most land allowed on 420 random worlds within a player's bounds, ten times each, and all 4,200 were built, each with the number of mountains the form gives (2026-12-24). On a crowded world the small islands come out smaller than asked, sometimes by a third or more.
- **Limits:** an admin can go past a player's ranges, where the form's limit on land is no longer reliable.

## History

### D-34 Snapshots come from the deity session, once per update, full plus deltas — *Decided*
- **Alternatives:** reading the data volume; `empdump`; per tick; full every time.
- **Why:** the volume is the server's (D-1), and `empdump` can't run while the server holds its locks. An update is when the world changes wholesale. A full snapshot every `WorldSnapshot::FULL_INTERVAL` turns with deltas between keeps growth down. `map`/`bmap` memory isn't captured because reading it writes it, so a replay shows what was true, not what each country remembered.
- **Evidence:** Checked 2026-08-22: `empdump` exits 1 with "Resource temporarily unavailable" while the server runs, including from the update hook.

### D-35 The gateway records the command journal; world state is reconstructed, not stored per command — *Decided*
- **Alternatives:** a world capture before and after every command.
- **Why:** the gateway already sees every line, so recording is one more field on a post it already makes. A capture per command would dwarf the game data. The journal skips keepalives, password-bearing commands, and answers to questions (which can be anything, including a telegram body or a password).

### D-36 History is admin-only while a game runs and public after — *Decided*
- **Why:** a running game's snapshots or journal would show a player what opponents are doing and planning (G-2). One predicate, `Game#history_visible_to?`, serves every page of it.
- **Decided by Jamie [D]:** a forum reference shows a finished game only, to admins as well. An admin has the timeline for a running game, and an animation's image is stored at a public address, so none is made while the game runs.

### D-37 Scrollback is one row per country — *Decided*
- **Why:** a country is already the unique player-and-game pair, and stays the same across a rename. `recent` grows cheaply; a sweep gzips it into `archive` past `Scrollback::SWEEP_THRESHOLD`.

### D-74 Snapshots and the command journal are kept for good, in Postgres — *Decided*
- **Alternatives:** thin a finished game's snapshots to its full ones; a size or age cap; moving old snapshots to R2.
- **Why:** both grow slowly enough that a cleanup job would cost more attention than the bytes it saves. Revisit if total storage nears what the database plan includes.
- **Evidence:** `rake game:snapshots` on production's vulcan (64×32 blitz, 2 countries, a turn every 10 minutes) on 2026-10-31 → 271 snapshots over turns 33–303, 765 KB in all. A full snapshot is about 16.7 KB and a delta about 1.2 KB, so with `FULL_INTERVAL` full snapshots are 61% of the total. That is about 2.8 KB a turn, or about 400 KB a day at this world size; the reconstructed turn-303 world is 799 KB of JSON. One snapshot is taken per update, so daily growth falls with longer turns, though not in full proportion: full snapshots stay the same size, while deltas grow as more changes pile up between updates. A delta holds only the rows that changed, so even when every row changes it is about the size of a full snapshot. At this world size, hourly turns therefore cost between about 70 KB a day (deltas as small as vulcan's) and about 400 KB a day (every snapshot full size).
- **Evidence:** `rake game:journal` on the same game, same day → 59 commands over turns 173–228, 10.5 KB, about 171 bytes per command gzipped. That's less than one full snapshot.
- **Not yet known:** how full snapshots grow with a larger world and more countries, how deltas grow with longer turns, and how many commands an active player sends in a day. Two light players in a small world are a lower bound.

## Backups

### D-38 Per-update archives from Empire's own hook, copied to R2 — *Decided*
- **Alternatives:** Hetzner volume snapshots; `empdump` exports.
- **Why:** the hook runs inside the update, when files are consistent. It always exits 0 because a non-zero exit makes Empire skip the update and stop the game's clock. Copies go to R2 so a lost VM loses nothing; everything else is reproducible from git, Neon and ghcr.io. Volume snapshots would be less frequent and harder to time. Archives contain every country's password, so `/backup` and the R2 bucket are as sensitive as the game itself.
- **Why a bucket of their own:** R2 makes everything in a public bucket readable, and the one Active Storage uses is public. An archive's address can be guessed, since it is a small game id and the minute of an update. `BACKUP_BUCKET` has no custom domain and no `r2.dev` address, and nothing falls back to another bucket when it isn't set (R-179).
- **Evidence:** `docs/backup-retention.md` (sizes, 2026-09-13). `docs/restore-runbook.md`: rebuilding a game after losing its container and volumes was rehearsed in development on 2026-12-22; no production game has been restored.

### D-88 Each game's row records the image it runs — *Decided*
- **Why:** a container keeps the image it was created from, so a restart of the game, of Docker or of the VM needs nothing from the app. That record goes with the container, though. If the VM is lost, the row in Postgres is what says which image can read the game's archive; the pinned image may be a later one that stores its data differently.
- **How:** the reconciler, which already lists every container, copies the image from Docker. That covers a game from before the column and a container replaced by hand, with nothing to keep in step.
- **Limits:** a container lost before the first run after it was created leaves no record; the pinned image of that day is the answer.

### D-89 Postgres keeps a copy of each game's config files — *Decided*
- **Why:** they live on a volume on the VM, and an archive holds only the data directory. They can't be rendered again: an admin can edit the schedule, and the econfig template and ship table change over time, while a world refuses to start without the ship types it was built with (D-84).
- **How [D]:** a table of its own with a column per file, sharing the game's primary key. Apart from `games` because nearly every request loads a `games` row and none needs about 14 KB of config.
- **Why stored when written:** one method writes the volume and then the row, so a schedule edit is never missing from the copy. The container check copies the files of games created before the table.
- **Alternatives:** uploading them to R2 beside the archives, which adds a second thing to fetch and to keep in step; reading every volume on every container check, which is three short-lived containers per game each time.

### D-90 A game nobody plays is warned about, then ended — *Decided*
- **Decided by Jamie [D]:** 10 days without a command from a person ends a game; the creator is mailed at 7 days that it will end in 3, and again when it ends.
- **Proposed by Claude [P]:** it covers every running game, an admin's included; a game nobody has played counts from its start; the end is counted from the recorded warning, so no game ends without its full notice, even one that was already idle when this was deployed or was stopped for weeks; a creator who holds a country gets the finished mail (D-82) as their second mail, not two mails at once.
- **Why the command journal is the clock:** it holds only lines a person sent. The keepalive and the pages' own reads aren't in it, so an open browser tab doesn't keep a game going. Neither does signing in or sending a site message.
- **Why it isn't in `Game::ENDING_RULES`:** those are what a creator chooses between, and this applies to every game whichever they chose. The reason is recorded in `ending_reason`, like any other ending's.
- **Alternatives:** mailing every player at 7 days, which could bring one back, at up to 20 mails a game against Brevo's daily cap; pausing an idle game rather than ending it, which frees the slot but leaves its players waiting on a world that may never move.

### D-91 A game can be open only part of the day — *Decided*
- **Decided by Jamie [D]:** outside its hours a game runs no updates and takes no command from a player, not even one that only reads. Staying up late to plan every move would otherwise be an unfair advantage. Players can still see their scrollback and the state of their page, and use messages and the forum. There is an update as the game closes and none as it opens. The hours are whole hours UTC, chosen on a 48-hour bar on which two handles can't be more than 24 hours apart.
- **Proposed by Claude [P]:** the updates count back from closing time, which keeps that last one whatever the interval; an interval longer than the hours is refused; so is a start outside them; joining a game still works while it is closed, since a new player can't do anything until it opens; the command field stays usable, with only Send disabled.
- **Why the site enforces it and Empire's `game_hours` stays empty:** `game_hours` ends every player session outside the hours (`may_play_now` in `src/lib/player/empdis.c`), and the map, nation and news panes are read on the player's own session because only that shows what the player may see (G-2). With it set, players couldn't see the state of their page while the game is closed. It also counts closing time itself as closed, which would drop the update there. Players reach Empire only through the site, so refusing their lines there is enough.
- **Why fixed in UTC:** `every 24 hours` in Empire's schedule is a fixed length of time, so following daylight saving time would mean rewriting every such game's schedule twice a year.
- **Alternatives:** `game_hours` with each player's panes saved as the game closes, which needs a read of every country in the moments after the last update and shows nothing when one fails; one `every N minutes` line with a `skip` for each update in the night, which has no end.

### D-92 The play page's panes can be collapsed — *Decided*
- **Decided by Jamie [D]:** the sidebar, the map and the sector inspector each collapse to a bar, to the left, up and to the right, for players who want only the command field and the scrollback (G-3). The choice outlasts the browser being closed.
- **Proposed by Claude [P]:** the choice covers every game in that browser rather than one; collapsed panes go on refreshing, so they are current when opened.
- **Why a cookie, when the page's other choices are in browser storage:** the server can read it, so the page arrives already collapsed instead of showing every pane for a moment first.
- **Alternatives:** a column on the user, which would follow the player to a phone, where a different choice is likely.

### D-39 The Empire image is public on ghcr.io — *Decided*
- **Why:** the VM holds no long-lived registry credential (CLAUDE.md § Production topology), and a public package needs none. The GPL also wants the source offered; the image is built from a public repo.

### D-93 The site credits Empire's authors on a page of its own — *Decided*
- **Decided by Jamie [D]:** a static page describes Empire, names the most important people in its history, and gives the version played here and its license. The games list, forum and account page link to it from a footer, and the manual's front page links to it.
- **Why:** the game is the work of many people over fifty years, and a player who arrives through this site would otherwise not learn that. The GPL also wants the changes and the source pointed out.
- **Where the facts come from:** Empire's `CREDITS`, `README` and `info/History.t`, its git log for the license changes, and the Wolfpack project's timeline (empserver.sourceforge.net/history.html, read 2026-12-22). Where they disagree on whether Langston gave Pare the source, the page follows the timeline, which cites its sources; `CREDITS` says he didn't.
- **Upkeep:** the version is written into the page, so moving the games to another Empire release means editing it.

## Communication

### D-40 Player-written text moves into Rails; game mechanics stay in Empire — *Decided*
- **Why:** three groups of commands, handled differently:
  1. text players write to each other (`telegram`, `announce`, `flash`, `wall`, `pray`, and the reader `wire`) is intercepted and handled in Rails, where it can be moderated and backed up;
  2. mechanics that happen to notify (`declare`, `consider`) stay, because relations affect combat; `declare` is rate-limited instead;
  3. text Empire generates (`newspaper`, `headlines`, and `read`) stays. With `telegram` intercepted, Empire's mailbox holds only the notices Empire writes itself (attacks, sales, a deity's changes), so `read` is how a player sees them.
- Each interception answers with where the feature went, so it doesn't read as a broken game. One that would have sent something starts with "Not sent.", so nobody takes a typed `telegram` for a delivered one.

### D-41 Moderation: block, report, two word lists, masking on render — *Decided*
- **Why:** blocks are between people, so they're global and work both ways, and the sender isn't told. The sender's Sent list therefore shows who a message was addressed to, which a message keeps for that purpose (`addressed_to`), not who it reached. Reports copy the text so they survive deletion. The replaceable list is a reading preference, so each reader switches it. The serious list isn't switchable, and every hit is recorded for an admin. Stored text is never altered, so nothing reported is destroyed. Ship and country names can't be masked after Empire stores them, so one with a word that begins with a listed one is refused, like a game's name (D-85).
- **Decided by Jamie [D]:** both lists cover any text a player types, not only messages and posts.
- **Why typed commands count:** a finished game's commands are public, in the replay and in forum embeds. A serious word in one is recorded when it is typed, while only the player can see it, because nothing looks at the commands again when the game ends.
- **Not covered:** text only its author or an admin sees (a player's own transcript, a search, an email address), and what an admin types, apart from names.
- **Blocking is the moderation between people; muting is not.** A block is placed by one player against another, works both ways and across games, and stops messages and hides forum posts between them. Pausing alerts (`pause_alerts`, the "Pause alerts" button) is a player's own setting that quiets the alerts for messages sent to them; it hides no one.

### D-42 The forum shares moderation and embeds pieces of finished games — *Decided*
- **Why:** one moderation implementation, two callers, so they can't drift. References that can't resolve, or whose game isn't finished, stay as text. Slices are rendered once in a job, keyed on (game, window, size, turns), and stored in R2, because rendering per page view would sink a small VM.
- **Decided by Jamie [D]:** one kind, `sector`, for a still map and an animated one; the animation counts its turns, and the rest of the line stays put.
- **Decided by Jamie [D]:** an animation covers at most 100 turns, a window has 2 to 10 rows each side of its center, and a game has at most 200 animations.
- **Decided by Jamie [D]:** a reference's options are named, `|size:3|turn:15..35`, and say "turn", the word the timeline and the captions use.
- **Why one reference per post:** showing one for the first time rebuilds the game's whole world, and a thread shows every post at once. Trying only the first, even when it can't be shown, is what bounds the work.
- **Why a reference in a link stays as text:** an embed is a figure with quotation marks and links of its own, so it can't go in an attribute or inside another link.
- **Why animations have a worker of their own:** a snapshot can only be taken of the current turn, so a queue blocked while a turn passes loses that turn for good. Solid Queue can't be told "every queue but this one", so `config/queue.yml` names them all and a spec checks the list (R-180). The worker is another process, which also keeps the drawing from slowing the other jobs' threads.
- **Evidence:** drawing 100 turns of a 128×128 world took 9 seconds on a development Mac and made a 3.5 MB file, with every sector in view changing every turn (2026-12-24). At size 10 the same took 34 seconds, 13 MB and about 125 MB of memory (2026-12-25). A real game changes far less.
- **Accepted cost:** anyone who can post can use up a game's 200 animations, and then nobody can add one.
- **Why still maps and units are cached:** a snapshot can only be read whole, so showing 115 sectors of a 128×128 world meant unpacking all 8,192 each time the page was viewed: 39 ms from a full snapshot and 205 ms with nine deltas on a development Mac, with a made-up world (2026-12-25). A finished game's turns never change.
- **Why the HTML, not the world:** the world is about 6 MB of JSON at that size, and picking the window out of it and drawing it would still be done each time.
- **Why the last captured turn is in the key:** a reference can name a turn past the end and shows the last one, and a snapshot already under way can land just after the game finishes.
- **Why the caption is part of the image:** a page can't tell which frame a GIF is on, so text beside it couldn't keep in step.
- **Why the file's name ends in `.gif`:** Cloudflare decides what to cache by the extension in the address, not by the type of the file (its Default Cache Behavior page, 2026-12-24). A file at the assets domain without one was fetched from R2 every time.
- **Not cached by Cloudflare:** a still map, which is drawn into the forum page itself so that its sectors can be pointed at.

### D-43 A few free commands are rate-limited here — *Decided*
- **Why:** Empire's BTU cost is the throttle for most commands. These cost nothing (or, for `declare`, too little) and either read the container's files, put text everyone sees, or read whole tables. The free maps and listings (`map`, `census`, `dump` and the rest) are ordinary play when typed, but scripted they write a steady stream of large broadcasts to the database every game shares; they share one generous allowance, so a player can't get more by switching between them. The limits are per country so moving to another address buys nothing, and they apply only at a command prompt, because at a question the first word is prose.

### D-54 Forum posting is limited per player and per address — *Decided*
- **Alternatives:** the generic per-address throttle alone (300 requests in 5 minutes, far above any person's posting rate); per-address only, in rack-attack.
- **Why:** forum pages are public, so spam there reaches signed-out readers too. A per-player limit (Rails `rate_limit`, keyed on the user) stops one account flooding without penalising others behind the same address; a per-address throttle stops one machine flooding through many accounts. The numbers are set well above a conversational rate and are [T].

## Help

### D-44 The manual is generated from Empire's `.t` sources, with hand-written overlays — *Decided*
- **Alternatives:** serving the built HTML.
- **Why:** the sources carry the page type, level, summary, synopsis and see-also list, which the HTML drops. The pages are Empire's text, so they are generated when the app is built and not committed (D-2); overlays are separate files, written here.

### D-79 Enslavement and nuclear attack are described seriously; uw are "unfree workers" — *Decided*
- **Why:** Jamie decided that for as long as Empire's rules include enslaving people, the game says so plainly, not with a euphemism or a joke. Empire named the item `u` "uncompensated workers", and its help glossary called that "a nicer name for slave". The item is now "unfree workers", defined as people who have been enslaved. The rest of the game's voice can stay casual. Text about acts that resemble real atrocities against civilians, in particular enslavement and using nuclear weapons in anger, is serious, without lecturing the player.
- **How:** the wording is changed at its source, in empserver-docker (the item table, server messages and help pages), and the manual here is regenerated from it (D-44). Playempire's own labels, plain-English questions and skills use the same names. New games leave the slave ship out (D-84); whether they should leave unfree workers out too is undecided (#110).
- **Limits:** a game keeps the image it was created with, so one created from an image older than empserver-docker 7537e7ed still prints the old names. The plain-English questions keep a rule for its old `read` question until no game runs such an image.

### D-84 New games have no slave ship — *Decided*
- **What:** every new game loads its ship types from `config/empire/ship_types`, Empire's `ship.config` without that type, named by econfig's `custom_tables`. `EmpireFiles::ShipTypes` makes it when the app is built (D-2). The manual leaves the type out (`config/empire/manual_removals.yml`), and the gateway answers `apropos` itself, because the server's own help files still list it.
- **Why:** Jamie doesn't want that atrocity made part of a lighthearted game put before the public, and accepts the change to strategy. What is lost is mostly moving unfree workers by sea in bulk: the ship carried 1,200, where a cargo ship (tech 20) carries 250. The frigate remains as an early troop transport.
- **Alternatives:** removing the type in empserver-docker, which needs a new image for the same result; renaming it, which leaves the same thing in the game under a euphemism (D-79).
- **Limits:** new games only. A world that already has a ship of a type its table lacks refuses to start, so an existing game could change over only if nobody has one. Unfree workers themselves stay: each country starts with some, and the starting number and the item are compiled into Empire.
- **Upkeep:** a custom table replaces Empire's whole, so the file is made from the same commit as the server image, and a change to Empire's ship table reaches new games with the image that has it (R-140).

### D-80 Empire's own text may be reworded; text signed by a person, and changelogs, may not — *Decided*
- **Why:** Jamie re-releases the game as open source and treats its text (server messages, help pages, item names) as free to edit. Text that a named person signed as its author is different: changing a word of it would need a note saying it was edited. Changelogs are historical records. Commentary about the game, written by players about what they enjoy, is held to a lower standard than text in which the game itself presents something.
- **How:** wording is changed at its source in empserver-docker, and the manual here is regenerated from it (D-44). Signed text is left word for word, or the whole piece is removed; that is why the Guide, God and Novice help pages, long commentary by named authors, were taken out of the server rather than edited. Changelogs keep their original wording. Not worth a change: a phrase that is only technically gendered ("a nice guy"), or a file whose only change would be one pronoun. Always removed, even from signed or historical text and without a note: a player's or country's name that refers to Nazi Germany. A word with wider use, such as "Wolfpack", stays. `config/empire/manual_removals.yml` can still drop a passage from the website's manual alone, but text that should go from both is removed in empserver-docker.

### D-45 Command grammar is generated from the server's command table — *Decided*
- **Why:** `empmod.c` has every command's argument form and permission bits. Prefixes resolve the way Empire's `comtch` does, against only the commands the country can see, so a hint never names a command the player couldn't run. Help never sends anything to Empire.
- **How:** generated when the app is built, with the other files that come from Empire (D-2).

### D-46 Paths come from Empire, not from Rails — *Decided*
- **Alternatives:** a pathfinder in Rails over cached sector data.
- **Why:** `move`, `march`, `navigate` and `explore` accept a destination and Empire finds the cheapest path with its real costs. A clicked destination for `move` or `explore` asks Empire's own `bestpath` on the player's session, which also keeps fog of war correct (G-2, G-3). Typed direction letters are drawn locally, which needs no cost model.
- **Exception:** a clicked destination one step from an `explore`'s starting sector gets that step's letter and `h`, filled in by the browser with no `bestpath`. Jamie's decision: the route is certain, and it is the one case of exploring into unowned land that needs no owned path to look up.
- **Explore:** Empire routes a typed `explore` destination through owned sectors only, so a clicked coordinate not owned yet would fail when sent. An explore's route is a path through owned sectors and one step into the new one, so the click asks one `bestpath` to the destination and its six neighbors (`@x,y:1`) and Rails adds the last step to the cheapest neighbor's path. Rails picks among Empire's own routes and adds one step it can check; it computes no path. Entering the destination costs the same from any neighbor, so the cheapest neighbor gives the cheapest route.
- **Limits:** `bestpath` needs both sectors owned, so for `move` outside the player's territory the click inserts the coordinate. For an `explore` with no route the line is left as typed, since a coordinate would fail. Any other failure falls back the same way, so the preview can only add help. Rails puts only validated integers into the `bestpath` line. `march` is not previewed yet; `navigate` is, by D-78.

### D-78 On trial: a ship's route for a clicked destination is worked out in the browser — *Decided*
- **Why:** Empire has no way to ask for a sea route without moving: `bestpath` uses land movement and only the player's own sectors (`best.c`), and sea routing (`MOB_SAIL`) is used only by `navigate` itself, which then moves the ships. So a click on a destination for `navigate` could only put in the bare coordinate. Jamie decided to try computing the route instead (#100), following Empire's own rule (`cost_sail`): the player's own map only (G-2), unknown sectors as open water, fewest steps, which for a ship is also the cheapest.
- **Scope:** supersedes D-46 for `navigate` only; `move` and `explore` keep asking `bestpath`. All of it lives in `sea_route.js` and `fillSeaRoute`, so it can be removed if it doesn't help play. Typed letters drawing the arrow from the flagship doesn't depend on it and would stay.
- **Limits:** the route may differ from Empire's in a tie, never goes through an ally's harbor (the map doesn't show alliances), and can run into land the map didn't show; Empire then stops the ships there and asks for the rest of the path.

### D-47 Plain-English questions are written from the C, and coverage is enforced — *Decided*
- **Why:** two early translations were wrong until checked against the code; a wrong translation is worse than none. The catalog lists every question a player can reach and a spec fails on any without a translation or a stated reason.
- **How:** the questions are Empire's text, so the list is generated and not committed (D-2). `prompt_examples.yml` holds what was written here: values for a question's blanks, and reasons. It names each question by its C file and a digest of its text, so a question reworded in Empire loses its example, and the spec says so.

### D-48 The route check reproduces the server's rules, as warnings only — *Decided*
- **Why:** seeing that a move will be refused before sending helps a newcomer (G-5). The map is only as fresh as its last refresh, so the server's answer still decides.
- **No estimate of what a move costs in mobility [D]:** working it out in the browser meant following Empire's own formula and cost tables (D-2), and a figure worked out any other way could tell a player that a legal move is impossible. Empire's `test` command gives the exact cost for 1 BTU; a button for it is #120.

### D-53 One prefix rule: `PrefixResolver`; the gateway's and the browser's copies are checked against it — *Decided*
- **Alternatives:** three hand-written copies; a plain-Ruby file shared by `lib/` and `gateway/`; generating the gateway's table from `PrefixResolver`.
- **Why:** a minimum abbreviation corrected in one copy stays wrong in the others. `EmpireCommandLimit` computes its numbers from `PrefixResolver.minimum_abbreviation`. The gateway can't load `lib/`, so `Empire::Interceptions` keeps literal numbers and a spec fails when one differs from what `PrefixResolver` computes; that is less machinery than a shared file or a generator for a table of a dozen entries. The browser works out command help itself so typing sends no request (#90); `command_line_help.js` matches prefixes against a catalog the server builds from `PrefixResolver`, and R-132 runs it and `EmpireCommands::CommandHelp` over thousands of lines and fails on any difference. The catalog carries each command's parsed arguments, so the form parser has no browser copy.

### D-81 A context line above the command field shows what the typed line could become — *Decided*
- **What:** the **context line** rule. Jamie's design (#90): blank to start, the matching commands while the command word is typed, the command's form once one matches, nothing for a sector, and the designations, or the one typed with its name, for `designate`'s second argument. The idle text it replaced, "Ready for a new command", said nothing the empty field didn't.
- **Why:** the help pane is beside the map and shows nothing until a word names one command; the line sits where the player is looking and answers "what can I type here" on the first letter (G-5). It is worked out in the browser from the help catalog, so it costs no request (D-53).
- **Claude's choices within it, open to review:** commodities get the same treatment as designations; a word that names no value lists every value again rather than going blank; an argument that is a choice of words from several sets (`load`'s `<COMM|"land"|"plane">`) gets no list; the line is monospace in the case typed, not the uppercase `pe-label` style, because `c` and `C` differ to Empire.
- **Alternatives:** a second copy of the logic in Ruby for R-132 to compare. Nothing on the server shows the line, so the copy would only be tested, never used; R-133 runs the browser's function under Node instead.

### D-56 The play page gains aids that bring a text game up to date without hiding it — *Decided*
- **What:** the rules under Play-page aids in ONTOLOGY: a game clock, command history, linked coordinates, transcript links, hidden-tab alerts, a sector inspector, map layers with distribution routes, units on the map, map navigation, a sector table, a warnings pane, a budget pane, news and relations, a "while you were away" summary, buttons for a question's answers, and a first-session checklist. Route preview (D-46, R-75) belongs with them.
- **Why:** a player shouldn't have to guess when the next update comes, retype a command, or read three columns of `census` output to see that their mines are failing (G-4, G-5). Each aid presents what Empire already says to that country, so the game stays the real one (G-3) and fog of war holds (G-2).
- **Alternatives:** a new client that replaces the command line with menus. That hides Empire's commands, which is what makes it Empire.
- **"While you were away" keeps a time beside the turn:** `last_seen_turn` gives the readable count of missed updates, and `last_seen_at` gives the "since" for messages and news, which carry times, not turns. The heartbeat is a minute coarse, so a player who leaves just before an update may be told they missed it. Headlines come from the player's own session: Empire shows every country the same news unless the `HIDDEN` option is on, which no game here sets (`xdvisible` in `src/lib/commands/xdump.c`), so a deity session would add nothing. Empire refuses the news table to a country in sanctuary, so such a player is told headlines start after `break`.
- **The checklist's steps follow the skill's first session:** break, then the sector table, explore, designate, move and budget. The page already shows what `census` and `map` print, so typing them taught nothing; the sector table is the part of the map pane a new player misses, because it sits below the map. Jamie's choice: that step ticks only from the player's own scroll, with no button that scrolls for them, since finding it is the point. It is stored on the country (`sector_table_viewed_at`) like the dismissal. The move step counts only civilians moved into a sector the player designated, because that is the move that builds a sector up; a move anywhere would tick for shuffling people between capitals. The checklist reads that from the command lines rather than from Empire, so a move whose path was answered at Empire's prompt, or a designation by radius or selector, doesn't count; the dismissal covers a player who did it that way.
- **The checklist's dismissal lives on the country:** a `checklist_dismissed_at` column, so it stays dismissed on every device. Browser storage was the alternative; it would bring the checklist back on a new device or after clearing site data.
- **A player's relations come from a read of their own, not the deity one:** the gateway's deity-only `/relations` returns every value unmasked for admin use, so the pane uses a separate `own-relations` read on the player's session, which Empire masks for that country (G-2). Every country's row is listed to a player (`xdvisible` has no case for the table); masking is per value, under the `HIDDEN` option (`src/lib/common/nstreval.c`).
- **The sector inspector is a panel always beside the map, not a popup:** Jamie's choice after playing. The layout never jumps and nothing covers the map. A click that fills a sector into a command leaves the panel alone, so a player can build a command from one sector's figures while pointing at others.
- **The sector inspector has one button, Designate:** Jamie's choice after the first production game. The panel's job is to show a sector's figures at a glance; more buttons pushed those figures into scrolling, and designating is the command a player most often decides from them.
- **Map aids use what the page already holds:** layers and the sector table read the map's own `xdump sect` data, and unit markers and the capital read the Nation pane's rows, rather than a second `xdump`. The gateway runs one command at a time per session, and the data is already there (G-3). The cost is that markers appear only after the Nation pane loads.

### D-57 Aids prefill commands; the player sends every one — *Decided*
- **Alternatives:** buttons that run a command directly, such as "Designate as mine" sending `designate` at once.
- **Why:** sending is what keeps the game hands-on, and a filled-in command line also shows the player the command they'd have typed, so they learn it (G-5). It also means no aid can spend BTUs or change the world without the player seeing the line first.
- **Scope:** few aids may be able to fill in a whole command; filling the command word or one argument counts. Which prefills turn out useful is found while building them.

### D-58 The app never runs a command that costs BTUs on its own — *Decided*
- **Why:** BTUs are the player's to spend. A pane or aid that ran `budget` (one BTU) after every update would quietly drain them in a game with BLITZ off. So the page runs only free commands itself, and output from a costly one appears only after the player types it, labeled with its turn (the **warnings pane** rule).
- **Evidence:** Read: `empmod.c` gives `map`, `bmap`, `xdump`, `version`, `sstat` and `starvation` a cost of 0 and `budget` a cost of 1.
- **Free reads still have a limit:** `starvation` is not in `EmpireCommandLimit`, so a player typing it is never throttled; the page's own read after an update is held to `StarvationReadJob::MIN_INTERVAL` per country, so a burst of turn changes costs one read. Only the latest read is ever shown, so it lives on the country row rather than in a table of its own.

### D-77 Distribution routes are Empire's `bestpath`, one per distributing sector, in one gateway read — *Decided*
- **Why:** The Distribution layer shows the routes goods will take at the update (#91). The update moves each sector's goods at the cost of the cheapest owned path to its center (`assemble_dist_paths` in update/finish.c), which is what `bestpath` reports, so asking Empire keeps D-46's rule that Rails doesn't compute paths. `xdump sect` and `bestpath` cost no BTUs (D-58).
- **Alternatives:** One `bestpath` per center with a `?xdist=…&ydist=…` condition: Empire applies a command's condition to both of its sector arguments, so the center itself would have to match it. Empire's `route` command draws the routes as a text map, but costs a BTU. One HTTP request from Rails per sector would hold a gateway read slot each; the gateway runs them in a loop on the session in one request instead (`Empire::DistributionView`), capped at `MAX_ROUTES`.
- **Cost:** one command per distributing sector each time the layer is chosen; the map redraws from that answer on reload, so a route changed by `distribute` shows after the layer is chosen again.

### D-59 On the play page, the keyboard belongs to the command field — *Decided*
- **Why:** Empire is played by typing. A player who clicks a map cell, a pane or a button to look at something should be able to type the next command at once, as at a terminal whose cursor is always ready (G-5). Up and down step through earlier commands and left and right move the cursor, as in a shell, whatever was clicked last.
- **Scope:** in the command field itself, Tab is reserved for completion and never moves to the next control; Shift-Tab still does, so the field never traps someone using only the keyboard. An open modal and any other text field keep their own keys. So do keys held with Ctrl, Cmd or Alt and Shift with an arrow, so copying and selecting text still work, and Tab, Enter and Space on a focused button, link, checkbox or radio, so the page can still be used from the keyboard alone. "/" is an ordinary character and types itself. The cost is that arrow keys no longer scroll the page or transcript; the scroll wheel and Page Up and Page Down still do.
- **Alternatives:** ordinary browser focus, where keys go to whatever was clicked last and the player clicks back into the field. Single-letter shortcuts for aids (say `m` for the map) don't fit either: on this page a letter is the start of a command.

### D-60 A country in sanctuary is told when a command needs `break` — *Decided*
- **What:** the **sanctuary hint**: as the player types, the help pane says that a command works once the country leaves sanctuary.
- **Why:** Empire's reply for a hidden command is the one it gives a typo, and a new player's first commands (`map`, `move`, `budget`) are exactly the hidden ones (G-5). It stays in the help pane, so the transcript shows Empire's reply as Empire sent it (D-61).
- **Alternatives:** rewriting Empire's reply, which breaks G-3; running `list` to see what the country can use, which is a command the player didn't send (D-58). The hint compares two contexts of the app's permission table, so typos and ambiguous prefixes get none.
- **Left out:** the same explanation for a missing capital or no money, since the app has no record of either without a new Empire read.

### D-61 The transcript holds only the conversation with Empire — *Decided*
- **What:** the play page's transcript shows what Empire sent and what the player sent it (commands, and answers to Empire's questions), and nothing the app writes itself. It looks like a classic text game. The app's own conveniences — help, refusals, turn changes, notices of messages from the app's own messaging — go in the panes and controls around it.
- **Why:** the transcript is the record of play, and the game it records is Empire (G-3). Text of the app's own mixed into it can't be told from Empire's at a glance, and makes the record less faithful to the game it records.
- **Allowed:** styling that adds no text — linked coordinates, alert marking of Empire's own flash and inform lines.

### D-83 An open page finds the output it missed by its place in the saved text — *Proposed*
- **What:** the **missed output** rule: each output carries where it was saved in the scrollback, and the page fetches what follows the place it has reached.
- **Why:** Action Cable doesn't resend messages, and a dead connection goes unnoticed for several seconds, so a player on a poor network lost whole replies with nothing to say so (G-4). The scrollback already holds every line in order, so a byte offset into it both shows that something is missing and says what to fetch.
- **Alternatives:** fetching the whole transcript on each reconnect, which is large late in a game, loses the highlighting of every line on the page, and can't tell a repeated line from a late broadcast; the command journal's sequence numbers, which flashes, informs and the player's own lines don't have.
- **Panes:** what else only a broadcast updates (clock, warnings, budget, checklist, unread count, command help's standing) comes whole with the same answer, so recovering them needs no extra request. The page replaces only what changed, so that an ordinary reconnect doesn't take a button out from under the player.
- **Cost:** one small request each time a play page's stream connects.
- **Left out:** a pane update lost while the connection stays up, since a pane has no position to show the gap; it is put right by the next fetch, the pane's next update or a reload. A flash or inform that was missed isn't counted in the tab title, nor is a missed message, though the unread count includes it.

### D-62 A start time that is blank or within the last hour means "start now" — *Decided*
- **What:** a blank `starts_at`, or one no more than `GameOptions::PAST_START_LIMIT` in the past, is stored blank, and the game goes running as soon as setup finishes. An earlier start is refused, and the admin amends it. This is the admin's form only: a player's form requires a start at least `PlayerGameCreation::EARLIEST_START` away (D-85).
- **Why:** an admin who picks a time and then spends a while on the form, or types a time a little behind, means "now"; refusing that time only makes them clear the field. A start hours or days in the past is more likely a wrong date or zone, so it is refused rather than guessed at.
- **Alternatives:** refusing any start more than a minute past, which turned a slow form into an error; accepting any past time as "now", which would hide a wrong date.
- **Consequence:** a game started at once has no reservations, so players need **join until sanctuary ends** (D-64) to get countries in it.

### D-63 Every page shows times in the viewer's browser zone — *Decided*
- **Why:** a player or admin reads a time to act on it, and a time in someone else's zone has to be converted in their head first. The admin also enters times in their own zone (R-107), so the pages that show them back use the same zone. UTC stays as the text without JavaScript, and a relative time needs no zone.
- **Alternatives:** a time-zone setting on each account, which a player has to find and keep right; UTC everywhere, which every player converts.
- **Left out:** mail, which has no browser zone, so it states UTC.

### D-64 Players can join a game until a country leaves sanctuary — *Decided*
- **What:** reserving before the start, and after the start claiming a free country at once, for as long as no country in the game has left sanctuary.
- **Why:** until someone breaks sanctuary nobody has moved, so a late player starts level with everyone else. It also lets a game started at once (D-62) get players.
- **Alternatives:** joining only by reserving before the start, which leaves a game started at once with no players; joining at any time, which drops a newcomer into a world others have already shaped. A reservation still holds a seat before the start, and is checked against the seat count there.

### D-65 Players have a display name they set once, and a record of their games — *Decided*
- **What:** a public name on the account, set by the player once; after that only an admin changes it. The account page shows games started, finished and won.
- **Why:** forum posts are public and need an author's name that isn't their email address. Setting it once keeps a name from being used for a while and then dropped to dodge a reputation; an admin can still fix a mistake.
- **Alternatives:** the email address (which the forum showed, #78); a country name, which changes from game to game; a name the player can change at will.
- **In games:** see D-69.

### D-66 Display name details — *Decided*
- **What:** at least 3 characters; unique ignoring case; a short reserved list (`admin`, `deity`, `pogo` and similar); refused if any word of it begins with one on the word lists.
- **Why:** the reserved list keeps a player from passing as staff or the deity; the word lists apply as they do to ship names.

### D-70 Display names and country names share one shape, and posting needs a display name — *Decided*
- **What:** at most `NameFormat::MAX_LENGTH` characters of ASCII letters and digits, in words separated by single spaces, starting with a letter, with no space at either end. The length is Empire's own limit for a country name. What a player types is squished rather than refused for its spacing. A player sets a display name before starting a forum thread or replying.
- **Why:** one rule for both names is one rule for players to learn, and a name made of words reads as a name. Leaving out punctuation and other alphabets keeps names easy to read, type and tell apart. Any Empire command that takes a country reads an argument starting with a digit as a country number (`natargp`, `src/lib/subs/natarg.c`), so a name starting with one could never be typed. Requiring the name before posting means no post goes up unsigned.
- **Consequence:** Empire splits a command line on spaces, so every line that carries a player's country name puts it in double quotes, which Empire's `parse()` (`src/lib/gen/parse.c`) strips. The gateway's password filters read a quoted name as one argument.
- **Alternatives:** anything Empire accepts (any printable character), which allows names that are hard to type into a command or tell apart; no spaces in country names, which kept them to one word; a shorter limit than Empire's, which buys nothing.

### D-67 Missed updates are not made up, and a start-now game keeps its update times across restarts — *Decided*
- **What:** when a game's server comes back after downtime, Empire runs none of the missed updates and runs the next one on schedule (the **updates after downtime** rule). A game with no start time gets its creation minute as the schedule's first line, so Empire counts the repeats from that rather than from its own start-up.
- **Why:** each update is a fixed number of ETUs (`info/Time.t`), so downtime pauses the world instead of crowding updates together, and the app runs Empire unmodified (G-3). Without the fixed line, every crash or restart would move all later update times, which players plan around.
- **Evidence:** Read: `update_get_schedule` and `update_sched` in `src/server/update.c`. Checked: `empsched` reads an anchored schedule with the same update times whenever it runs (R-20). The restart itself isn't run in the suite: it takes minutes of waiting for update times to pass.

### D-68 The admin dashboard reports game containers that crash — *Decided*
- **What:** a container Docker is restarting after a crash, or restarted within `AdminAnomalies::RESTART_WINDOW`, is listed with its restart count, from Docker's own `RestartCount` and state.
- **Why:** Docker's restart policy brings a crashed game back quietly, so a game crashing every few minutes looks merely slow from the outside (G-8).
- **Alternatives:** reading crash lines from the container log, which depends on wording; a stored history of restarts, which the weekly admin summary keeps (D-73) but the dashboard doesn't need.

### D-73 A weekly email tells each admin what happened and what looks wrong — *Decided*
- **What:** every Monday at 13:00 UTC (morning on the US east coast), each admin gets one mail covering the past week: game containers that crashed and were restarted by Docker, with counts per game; the games created, started and finished; and whatever the admin dashboard flags at that moment. The crash counts come from `ContainerRestart`, which the reconciler fills every 10 minutes from the listing it already makes.
- **Why:** the dashboard shows anomalies only while someone is looking, and Docker restarts a crashed game quietly (D-68). Docker's own count resets when a container is started by request, so a week of crashes needs a history kept by the app. A crash and a reset to a higher count between two looks would be undercounted; at 10 minutes apart that is rare.
- **Alternatives:** a daily mail, more than the admin needs while games are few; storing the last seen count on the game row, which would put a monitoring field on every game.

### D-69 Players are known by country during a game, and by country and display name after it — *Decided*
- **What:** while a game runs, every page names a player only by their country, to everyone but the deity and the admin. Once it is finished, the game page's standings show each country with its player's display name beside it. A player's email address never appears on either.
- **Why:** who is behind a country isn't a game fact (D-51): knowing it lets players carry alliances and grudges in from outside the game. After the game, credit for how a country did belongs to the player, and the display name is the public name chosen for that (D-65).
- **Alternatives:** naming players during the game, which lets outside relationships shape play; never naming them, which leaves a player's record with nothing anyone else can see.

## Site

### D-49 One admin flag; non-admins get 404 — *Decided*
- **Alternatives:** a roles table; 403.
- **Why:** there is one admin. A 404 means a non-admin can't tell admin pages exist. Admins pass the launch gate so they can set up a launch.

### D-50 The site is gated by a Flipper flag until launch — *Decided*
- **Why:** see CLAUDE.md § Launch gate.

### D-51 Players are shown by country name, not user name — *Decided*
- **Why:** a user's identity isn't a game fact. After a game ends, see D-69.

### D-52 Specs keep the Rails layout and name the criteria they check in comments — *Decided*
- **Alternatives:** one directory per criterion; RSpec metadata.
- **Why:** the ordinary Rails layout is what every Rails tool and reader expects. A `# R-n` comment links a spec to its row without moving it.

### D-87 A pretend game of Empire plays behind the homepage — *Decided*
- **What:** the **homepage game** rule.
- **Decided by Jamie [D]:** a hex map with a small fake game on it that looks amusingly realistic to someone who knows how these games go; its stages and roughly when each happens; green for exploring and red for battle; faint, behind the text, ignoring the pointer; a still map for reduced motion; nothing running in a hidden tab, no requests, and no new dependency; the page opening on a game about 10 seconds in whose ships sail sooner, because many visitors leave before a game from the start gets going; news chosen by importance, fading after 5 seconds when nothing follows it; a mark on the map where the news happened, much larger for a nuclear strike; treaties and betrayals, in a notice of their own that stays up, on phones too; planes that cross the sea and bomb something; the winner's land brightening before the map fades.
- **Proposed by Claude [P]:** each country's name in the news in the color of its land, because otherwise nothing says which is which; which news counts as major, and how long each kind stays; treaties being against the largest country; a traitor's transports waiting off its ally's coast first, so that a betrayal is followed by an attack someone can see; the notice about treaties going above the title, the one place the page's own text never reaches on any window; a strike being shown at once, and marked on phones though the news isn't; a tint for each country; made-up countries, some from old books and films; the country that never shows up, guerrillas taking conquered land back, and a warhead late in some games, because real games have them; larger hexes on a wide window, so ships still meet within a minute; the square grid staying on every other page, since those are for reading and filling in and the movement would only distract.
- **Why the rules are a module of their own:** they read no clock and use a seeded random number generator, so a spec can play a whole game in a fraction of a second and get the same one each time.
- **Where it differs from Empire:** relations there are one country's declaration toward one other, so nobody signs a treaty against a third. The game shows what players do by agreement as if it were a rule, because "against" is what makes the story clear in one line.
- **Why one canvas:** a window holds two or three thousand hexes. Only those that changed are redrawn, which took about 0.2% of one processor core's time in scripting, at 1440×900 and 2560×1300 (headless Chrome, 2026-12-21).
- **Why a hex flashes red at most once a second:** fast red flicker can bring on a seizure, and accessibility guidelines draw the line at three flashes a second (WCAG 2.3.1).
- **Alternatives:** replaying a real finished game, which needs one to exist, a request to fetch it, and hours squeezed into two minutes; a recorded video, which is a download and the same every time.

### D-94 A finished game's map and replay show the whole world, in the homepage's style — *Decided*
- **What:** the **picture the world** and **replay** rules.
- **Decided by Jamie [D]:** after a game is over its map and its movie show every sector as the deity sees it, whether players reached it or not, and are dense, colorful and interesting, taking the homepage's game (D-87) as the inspiration; color on land isn't spent on height, but shows what a sector holds (people, soldiers, goods) together with its efficiency; the sea keeps its shading by depth; land nobody owns is a neutral gray, brighter where the ground is richer; names go near a country, in the sea and not on its land, and don't jump about during a replay.
- **Proposed by Claude [P]:** how much each thing in a sector counts, soldiers most, and how much of it is plenty (`WorldPicture::HOLDINGS`); the replay playing on the game's own page as well as the timeline; headlines worked out from the snapshots; quiet turns passing quicker; the same look for forum embeds and slices, with a window that reaches further than the old one; eight country colors, with names on the map because colors repeat and not everyone can tell them apart.
- **Why each thing in a sector has its own scale:** adding up raw amounts would show little but the largest stockpile. Efficiency alone would go flat, because most working land reaches 100%.
- **Why a name's place ignores everything that changes:** placing names around each turn's units or borders would fit them a little better, and move them from turn to turn. The coastline never changes, so a name moves only with its capital.
- **Why it doesn't break fog of war:** history is public only after the finish (D-36). A running game's map still comes from the player's own session (D-15).
- **Why SVG and not a canvas, as on the homepage:** the server draws the first picture, so the map is there without JavaScript and a spec can read it; the hover text comes from the elements; and a turn changes few hexes.
- **Why the movie is data and not a video:** one small file (23 KB before compression for a 49-turn game with one active player, 2026-12-24) gives every turn, both directions and any screen size, with nothing to render or store.
- **Why the slice paints through masks:** Active Storage turns off libvips's SVG reader because it isn't safe with uploaded files, and turning it back on would do so for uploads too.

---

## Open questions

- **Q-9 How does a block between two players affect joining games?** Today a block stops messages and hides forum posts between them, and does nothing to which games they can both join. Options: (a) leave joining alone; (b) refuse a reservation or join when the game already holds a player the joiner has blocked or been blocked by, saying only that the game isn't open to them; (c) warn the joiner and let them choose. Things to settle with it: whether the blocked player can tell, since today a block is silent (D-41); and what happens to a game both already hold when the block is placed. *No recommendation yet*: it depends on how private blocks should stay.

## Deliberately left out

- An LLM pass to catch people getting around the word lists. It's the only moderation piece with a running cost and the only one that can be wrong.
- Volume snapshots of game data (D-38).
- A pathfinder in Rails (D-46).
- Choosing a starting country (D-24).
- Ephemeral sessions (D-6).
- A separate admin command endpoint on the gateway; admin commands go through an ordinary deity session.
- Parsing combat narrative; the outcome is in the tables and the news.
- Running game containers under gVisor (`runsc`), which would answer their system calls in a sandbox instead of the host kernel. It needs no KVM, unlike a unikernel or a VM per game, which the production VM can't run (it has no `/dev/kvm`, checked 2026-10-18). Set aside indefinitely: the unprivileged, shell-free container is enough for now.

---

## How it's used, and how it's abused

**Normal use.** An admin or a player creates a game; players reserve a country and get a
reminder; at the start time the reservations become countries and updates
begin. A game started at once, or one with free countries, takes players who
join until some country leaves sanctuary. Each player plays from one page: the transcript, the map and nation
panes, messages, and help as they type. When the ending rule is met the game
finishes, and its history becomes public.

| Abuse | Prevention | Criteria |
|---|---|---|
| Learning who is online from Empire's `players` / `country` | both intercepted | R-5 |
| Reading another country's password through deity output | output of password-bearing `edit` discarded; `passwd` removed in the decoder; journal and trace exclude or redact | R-6, R-7, R-14, R-37, R-78 |
| Making the gateway write files, run commands or read files | redirection refused at a command prompt; redirect, pipe and execute requests refused | R-4 |
| Locking a country out by renaming it in Empire | `change` intercepted; renames only through Rails | R-5, R-25, R-26 |
| Seeing opponents through history or embeds during a game | one history predicate, 404 otherwise; forum references show finished games only | R-42, R-50 |
| Seeing deity data in a player view | player views use the player's own session; deity endpoints refuse non-deity sessions | R-79 |
| Two players grabbing the same country | `FOR UPDATE SKIP LOCKED` | R-25 |
| Spamming someone with relation-change notices | `declare` rate-limited; alerts can be paused | R-38, R-39, R-34 |
| Flooding announcements, flashes, telegrams or `xdump` | strict / relaxed limits per country | R-38, R-39 |
| Flooding the shared database with broadcasts from free big-output commands (`dump`, `census`, `map`) | one listing limit per country across all of them | R-38, R-39 |
| Hammering the map so the server keeps writing to disk | map and nation reads limited per country; panes reload after output, throttled | R-17 |
| Filling the web threads every game shares, so the gateway's output posts time out and are dropped | 10 web threads, of which pane reads may hold all but two at once | R-122 |
| Tying up a country's session with Empire commands by choosing the Distribution layer over and over | at most `MAX_ROUTES` `bestpath` reads per choice; a per-country limit on choices; each read takes a pane read slot | R-129, R-122 |
| Harassing a player by message | block (both ways, silent); report; serious list recorded | R-43, R-45, R-46, R-47 |
| Offensive ship or unit names | `name` refused when a word of it begins with a listed one | R-48 |
| Smuggling markup through game text into linked coordinates (D-56) | output escaped before any link is added | R-93 |
| Forum spam | per-player thread and reply limits; per-address `forum/ip` throttle | R-80 |
| Calling internal endpoints without the secret | 401; the rack-attack exemption requires the secret | R-13 |
| Bypassing Cloudflare to forge client addresses | origin firewall, checked by `bin/check-origin-firewall` (CLAUDE.md) | manual |
| Exhausting the host with games | a per-player cap on pending or running games, and a site-wide cap; bounds on world size, countries and update speed; memory and CPU limits per container | R-141, R-142, R-143, R-22 |
| Creating and ending games in a loop, each building a container and running fairland | at most `Game::PLAYER_CREATIONS_PER_DAY` creations per player in 24 hours, ended games included | R-144 |
| Filling the site cap so nobody else can create a game | each player holds at most their own cap; a site cap of `Game::MAX_PENDING_OR_RUNNING_GAMES`; starts at most `LATEST_START` ahead | R-142, R-143, R-141 |
| Using a game they created to see the deity's view | the creator gets no admin power; admin pages 404 for them | R-147 |
| Ending someone else's game | only the creator's own games are found; anyone else gets 404 | R-146 |
| An offensive game name | new names checked against both moderation lists, on creation; the form's own check as the name is typed is a convenience, limited to 60 a minute, and tells a player no more than submitting the form would | R-145, R-154 |
| An offensive ending reason, shown on the public game page and mailed to every player | a creator's reason checked against both moderation lists | R-146 |
| Turning a compromised game server against the app or the host | game containers on their own internal network with no host address on it; unprivileged; no shell in the image | R-85, R-87, R-88 |
| Escaping the container template | only the game-containers service has the Docker socket; it takes a game id and checked data, never an image, command, mount or capability, and builds every setting itself | R-89 |
