# Running the server: time, updates, backups, configuration

Facts about how `emp_server` behaves as a long-running process. The C paths
are in the Wolfpack Empire 4.4.1 tree; `doc/schedule`, `doc/backups` and
`doc/xdump` beside it are the written references.

## How Empire time works

`src/lib/common/game.c` explains it in its header comment: a turn ends with an
update, the Empire clock ticks `etu_per_update` times per turn, and when
updates move around in real time (a schedule change, downtime) the duration of
one ETU adapts.

Concretely, `secs_per_etu = (next_update - last_update) / (etu_per_update -
tick)`. **The length of an ETU is derived from the gap to the next scheduled
update.** Everything that accrues per ETU (mobility, BTUs, happiness,
education) slows down when the next update is far away; production happens
only at updates. Spacing updates out is therefore the pause mechanism: nothing
is stopped, and time thins out on its own.

## The four ways to control pacing

1. **The `schedule` file** (`doc/schedule`; installed as
   `<etc>/empire/schedule`). Any weekly pattern is expressible; the shipped
   default is `every 10 minutes`. The server re-reads it on startup, after every
   update, on the deity `reload` command, and on `SIGHUP`.
2. **`game_days` / `game_hours`** (econfig). A hard gate: outside the window
   `may_play_now()` returns 0 for every non-deity country, and `insert_update()`
   drops out-of-window updates from the schedule (with `game_hours
   "18:00-24:00"` and `every 10 minutes`, `empsched` printed 18:09 as the next
   update, not 10:09). It is one set of days AND one time range, so "weekday
   evenings plus all weekend" cannot be written. It is econfig, so changing it
   needs a restart: `reload` re-reads the schedule, not econfig. Left empty,
   players can log in at any hour and only the schedule decides whether time
   moves. Playempire leaves it empty always: a game with hours of play gets
   them from its schedule and from the site refusing commands (D-91).
3. **`turn off` / `turn on`** (deity, live). Sets `game_down`: non-deity
   countries are locked out and shown the message, deities still play. The
   message is read through the telegram editor, so it arrives as argument
   prompts, one line each, ended by a lone `.` (see `references/protocol.md`).
4. **`disable` / `enable`** (deity, live). Updates stop but play stays open: a
   scheduled update is logged and skipped, the game file is not advanced, and
   the clock parks at end-of-turn. `shutdown` runs this for you first.

## Stopping the server

- **`docker pause` (the cgroup freezer) makes updates silently skip.** In
  `src/server/update.c`, an update whose time passed more than 60 seconds ago
  gets `logerror("Missed the update!")` and nothing else; the turn never
  happens. Every open session also exceeds `max_idle` and dies. `docker stop`
  and `docker start` are the supported way to take a server down: the clock
  adapts on restart, and SIGTERM prints "Server shutting down on signal 15" and
  exits cleanly (checked with `emp_server` as PID 1).
- **`shutdwn()` waits for player threads (`shutdown_lock`) but not for the
  update thread (`update_lock`).** Stopping during an in-flight update can cut
  `update_main()` off mid-write. `xdump updates` shows when the next one is.
- **An update aborts commands in flight** (`update_run`, `src/server/update.c`).
  A command can die between its argument prompt and the answer, and the docs say
  whether that prompt consumed a line "is unpredictable". The abort comes before
  the update takes the write side of `update_lock`, which every running command
  holds for reading (`dispatch.c`). It flags each player's command as aborted
  and wakes that player's thread, so a player who leaves a command waiting on a
  question can't hold the update off.
- **The data directory belongs to the server alone.** The files are binary with
  no cross-process locking; read state through the protocol, never off disk.

## Backups

Never copy the data directory of a running server: files change during the copy
(`doc/backups`).

- **Physical copy: the only complete backup.** The data directory holds files
  that are not tables and so appear in no `xdump`: `tel*` and `ann` (telegrams
  and announcements), `map` and `bmap` (each country's map memory), and
  `power`. Take it with the server stopped.
- **`empdump -x` writes the whole game as text that `empdump -i` can re-import.**
  It cannot run while the server is up: it takes a read lock on each table
  (`open_locked`, `src/lib/common/file.c:174`), `emp_server` holds the write
  locks, and it exits 1 with `Can't open sector (Resource temporarily
  unavailable)`. That includes running it from `pre_update_hook`, which is a
  child of the server and behind the same locks. Either stop the server first
  or ask a deity session for `xdump`, which is the same data without locks.
- **Both the archive and an `empdump` export contain every country's password
  in clear text** (the nation table's `passwd` column). Treat them as secrets.
- **`pre_update_hook`** (named by econfig) runs before each update. **If it
  exits nonzero, `update.c:196` skips that update**, and the game's clock
  silently stops advancing. A hook that archives should exit 0 whatever happens.
  Here it is `empire-backup`, a static program in the game image
  (`empserver-docker`'s `docker/empire-backup.c`). The server runs it through
  `system()`, which starts `/bin/sh`, and the image has no shell: its
  `/bin/sh` is `empire-backup` too, and refuses any other command.
  There is no post-update hook; to learn an update finished, poll `xdump game`
  (its `turn` field) or compare against `xdump updates`.

## `lost`, corruption, and starting up

- **`lost` is a notification queue, not a sign of corruption.**
  `lost_and_found()` (`src/lib/subs/lostsub.c`) records ships, planes, nukes,
  land units and sectors that left a country's ownership or sight, with a
  timestamp, so `lost` can report what disappeared since the player last looked.
- **A server that finds inconsistent state refuses to start.** `init_server()`
  calls `ef_verify_state()` (`ef_verify.c`) at startup. `emp_server -F` forces
  past that verdict; keep it off the normal command line.
- **`emp_server -d` also sets the internal-error handler to `abort()`**, so
  `-E` must come after it: `-d -E nothing`, not `-E nothing -d`.
- The thread package defaults to LWP on glibc (`--without-pthread` makes that
  explicit).
- The regression suite (`make check`) passes on x86-64. On arm64 one test fails
  (`smoke/journal.log`, production figures off by one unit): a floating-point
  rounding difference against expectations recorded on x86-64. The game plays
  correctly either way, but the suite is a safety net only on x86-64.

## Configuration (`econfig`)

- **econfig is read at startup only.** The key list and defaults are in
  `include/optlist.h` and `econfig-spec.h`.
- **Omitting a key is not neutral.** `opt_BLITZ` is compiled in as 1, so an
  econfig that does not mention it produces a blitz game; state it explicitly,
  along with `WORLD_X`, `etu_per_update` and the rest.
- **BLITZ does four things at once**: BTUs refill instead of running out
  (`dispatch.c:82`); `players` shows everyone to everyone (`play.c:53,82`);
  the `sanc` login command exists (`login.c:176`); and `change country` is free
  (`chan.c:58`). `country` never consults it. For a finer dial than the bundle,
  use `max_btus` (the cap), `btu_build_rate` (accrual from population) and
  `etu_per_update` (how much time a turn is worth).
- **A running server can report its own configuration.** `xdump version *`
  returns one column per econfig key and per option (110 columns on 4.4.1,
  `BLITZ` among them); `xdump meta version` names them. The values are what the
  server booted with, not what a config file says now.
- **`pconfig` with no argument prints the compiled-in defaults**, not the
  running server's values. Give it the file to see what a server was started
  with: `pconfig <path to econfig>`.
- **`custom_tables`** names files, relative to the econfig's directory, that
  replace a whole configuration table (`read_custom_tables`,
  `src/lib/common/conftab.c`). Types not in the file are gone, and a world with
  a unit of such a type refuses to start. Playempire's games load their ship
  types this way (D-84); `version` then ends with "Customized in this game:
  ship-chr".
- **`max_idle` is in minutes** (`econfig-spec.h:204`).
- **`privip`** lists the addresses allowed to log in as the deity. The shipped
  default is `"127.0.0.1 ::1"`, so a deity login from any other address,
  including another container, is refused until econfig widens it.
- **`keep_journal`** makes the server write every input line verbatim before
  parsing it (`journal_input`, `src/lib/player/login.c:101`), so with it on the
  journal holds `pass <password>` for every login.
- **Compiled-in deity password.** Country 0 starts with a password built into
  the source, identical on every fresh server; replace it with `edit c 0 r
  <new>` before exposing the port to anything.

## Creating a world and its countries

- **`fairland` chooses each capital while it grows the continents and writes
  the choice to a script of `add` and `newcap` lines.** Nothing else records
  the coordinates; they never reach the game data, so once the script is gone
  the placement can only be guessed at. The script's `add` lines carry
  placeholder passwords. Rails reads the script from the game's data
  volume when the game is created and stores the capitals in Postgres
  (`planned_capitals`); setup reads them from there.
- **`execute <script>` reads the file on the client's machine**, so a script
  inside the server's container is not reachable from a client elsewhere (see
  `references/protocol.md`). Issue `add` and `newcap` directly instead.
- **`add <number> <name> <password> p` is fully argument-driven for an unused
  number.** Replacing a country still in `STAT_NEW` makes it ask "Are you
  sure? ".
- **A country made by `add` cannot play yet.** `STAT_NEW` grants only the
  `NONVIS` bit (`src/lib/player/init_nats.c:68`), so `map`, `census` and every
  other `NORM` command answers "not a legal command". It needs a capital
  (`newcap <country> <x>,<y>`, which requires a land sector) and a status of
  sanctuary or active. Its BTUs start at 0. `newcap` sets its BTUs to
  `max_btus` and its cash to `start_cash` (compiled-in defaults 640 and 25000,
  `src/lib/global/constants.c`), and fills each starting sector with as many
  civilians as it holds (`max_pop`, `src/lib/commands/new.c:137`).
- **`edit c <n> r <new>` sets the password and echoes both**: "Country
  representative of X (#1) changed from <old> to <new>". Discard the whole
  output; redacting only the new value leaves the old one. `edit c <n> n <name>`
  renames a country without the cost and confirmation `change country` has.
