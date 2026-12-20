# Countries: names, passwords, mailboxes, and what is visible

## The nation record

`struct natstr`, `include/nat.h`. The fields that matter outside the game:

```c
enum nat_status nat_stat;    /* see the status table below */
int nat_flags;               /* six player toggles, plus NF_SACKED */
char nat_cnam[20];           /* country name  -- the login credential */
char nat_pnam[20];           /* "representative" -- the password, in the clear */
char nat_hostaddr[46];       /* host address of last user */
char nat_userid[32];         /* user id of last user, may be empty */
short nat_btu;               /* Bureaucratic Time Units remaining */
int nat_money;
```

Country **0** is the deity, conventionally named POGO. Players are 1 upward, to
`MAXNOC`, which is fixed at 99 — `configure.ac` hardcodes it with the comment
"Can't be bothered to make MAXNOC configurable right now".

## Status

`enum nat_status` (`include/nat.h:48`) — the comment warns that the order is
load-bearing, because inequality comparisons and array initializers depend on
it.

| Status | Meaning |
|---|---|
| `STAT_UNUSED` | slot never filled |
| `STAT_NEW` | created by `add`, not yet playing |
| `STAT_VIS` | visitor |
| `STAT_SANCT` | in sanctuary — protected, and cannot attack |
| `STAT_ACTIVE` | sanctuary broken, playing normally |
| `STAT_GOD` | deity |

The six flags a player can set with `toggle` are `NF_INFORM`, `NF_FLASH`,
`NF_BEEP`, `NF_COASTWATCH`, `NF_SONAR` and `NF_TECHLISTS` (`include/nat.h:239`).
`NF_SACKED` is in the same field but is game state, not a preference.

Status drives the permission bits; see `references/commands.md`. Note the
asymmetry that a `STAT_NEW` country skips the cost and confirmation in
`change country`, which only guards `STAT_ACTIVE`.

## The name is the credential

`natbyname` (`src/lib/player/nat.c:39`) walks the nation file comparing
`nat_cnam` with `strcmp`. There is no code path that looks a country up by
number at login. The `coun` login command takes the name and nothing else.

`check_nat_name` (`src/lib/subs/natsub.c:41`) is Empire's own validation. It
refuses a name that is 20 characters or longer, contains a control character,
is entirely blank, or duplicates **any** existing country — including country
0. A uniqueness check that only looks at player countries will miss the deity.

Empire splits a command line on spaces, but `parse()` (`src/lib/gen/parse.c`)
treats double quotes as a toggle and strips them, so `coun "New Freedonia"`
arrives as one argument. The app allows spaces in names (`NameFormat`, D-70)
and quotes the name on every line it sends: `coun` in `Session#login`, `edit c
… n` in `EmpireCountryRename`. Players typing a country into a command have to
quote it too, or use its number.

Any command that takes a country (`natargp`, `src/lib/subs/natarg.c`) reads an
argument starting with a digit as a country **number** via `atoi`, and
otherwise matches names by unique prefix (`cnumb`). So a name starting with a
digit can never be typed, and `NameFormat` requires a leading letter.

## The password is the "representative" field

`nat_pnam`, compared at `src/lib/player/nat.c:62`:

```c
if (strcmp(np->nat_pnam, pass) == 0)
```

Nineteen usable characters. Stored in the clear — `change` prints "(note: these
are stored in plain text.)" before writing it.

Three places a password appears on the wire, each recognisable by position, and
each redacted or withheld by the gateway's trace:

```
pass <password>                        the login handshake
add <number> <name> <password> p       creating a country (deity)
edit c <selector> ... r <value>        setting one (deity)
```

`edit c <n>` with no key prints the **whole** nation record, including
`Representative <r>: ...` (`src/lib/commands/edit.c:231`), so its output is
discarded by the gateway rather than redacted — redaction would have to know
the server's exact wording, which is the server's to change.

Standing rules that follow: never dump the `nat` table, never read an
`empdump` export (as deity it contains every password), keep `keep_journal 0`,
and never publish port 6665.

## What a player can see: selectors

`src/lib/common/nsc.c` defines a table of *selectors* per record type — named
fields usable in `xdump`, in `dump`, and in conditions like
`census * ?owner=3`. Two flags gate them:

- **`NSC_DEITY`** — deity only.
- **`CA_DUMP_NONE`** — never included in a dump.

Countries have two selector tables. `cou_ca[]` is the **owner's** view;
`nat_ca[]` is the **public** view, derived from it at startup
(`nsc.c:818`) by setting `NSC_DEITY` on everything except `cnum`, `timestamp`,
and the selectors already marked `CA_DUMP_NONE`.

The password entry (`passwd`) carries both flags in both tables.

Enforcement is in three places, and all three check the same flag:

- `xdump.c:245` and `:290` skip `NSC_DEITY` fields unless `xd->divine`, which
  is only true for `STAT_GOD` (`xdump.c:98`).
- `nstr.c:455` refuses a deity-only selector in a condition or a `dump` field
  list.

So `xdump` and `dump` cannot leak a password or another country's private
fields to a player, even though `xdump` itself requires no permission bits.
`c_xdump` additionally refuses game-state and view tables outright unless the
caller is `STAT_ACTIVE` or a deity.

`nation` (`src/lib/commands/nati.c`) refuses a report on another country unless
the caller is a deity. `players` (`src/lib/commands/play.c`) prints a session's
address only for the caller's own session or for a deity, and shows non-allied
countries not at all.

## Reading the game through `xdump`

`xdump` is self-describing: `xdump meta <table>` returns each column's name and
type at run time, so a decoder needs no hard-coded schema (`doc/xdump` is the
reference). 4.4.1 has 51 tables: 17 game state, 9 configuration, 21 symbol
tables and 4 meta tables.

- **Sanctuary blocks it.** For game-state and view tables, `c_xdump` allows
  only `STAT_ACTIVE` or a deity and otherwise prints `Access to table sect
  denied` then `command failed`. A country in sanctuary can use the text
  commands but no `xdump` of its own state until it runs `break`.
  `map` and `bmap` are also unavailable in sanctuary, but they fail
  differently: `"map" is not a legal command` plus a `Try "list of commands"`
  line. Neither reply is an `xdump` header or a grid, so a parser must check
  for them or it will read a refusal as "nothing seen yet".
- **`break`** confirms with one line per sector, `<x,y> is no longer a
  sanctuary.` (`src/lib/subs/bsanct.c`, called from `c_break`). `c_break`
  refuses a second run because it checks `nat_stat != STAT_SANCT`.
- **The server filters by who is asking.** `xdvisible()` shows a player only
  what they own: the same 13x9 window returned 2 records as the owning country
  and 39 as a deity. Ask on the player's own session for anything a player
  sees; a deity session has no fog of war, so its output must never feed a
  player's view.
- **A dump's shape depends on who asked.** A non-deity's `xdump sect` omits
  every deity-only column from each record instead of sending nulls: 70 fields
  against `sect`'s full 78, the gap being the 8 columns flagged `deity` in its
  meta (`loyal`, `dterr`, `elev`, `mines`, `pstage`, `ptime`, `che`,
  `che_target`). A decoder can tell which shape it has from the first record's
  length against the two possible totals.
- **A symbol table is a two-column table: an integer, then a string**
  (`nation-status`, `plane-flags`). A column that refers to one decodes to a
  name (`nat.stat` to `active`); a column that refers to a richer table, such as
  a sector's `des` into `sect-chr`, is a plain integer key into that table. A
  key of `-1` is the documented null.
- **String escaping.** A quoted string never contains a literal space; the wire
  form writes it `\040`, and a backslash is `\134`, so a record splits on plain
  spaces.
- **`-chr` tables (`ship-chr`, `plane-chr`, `land-chr`, `nuke-chr`,
  `sect-chr`) hold type definitions** that each unit's or sector's `type` or
  `des` points into. They are filtered by the country's **tech level**, not by
  ownership: at tech 0 a country saw 2 of the 35 ship types and no plane, land
  or nuke types; a deity sees all. Technology only rises, so a country's own
  units never fall outside the `-chr` rows it can see.
- **A `-chr` row's `name` starts with the type's short code**: `frg  frigate`,
  `f1   Sopwith Camel`. Anything showing a type to a player has to strip the code
  itself. Its `flags` column decodes to a list of names (`torp`, `supply`), which
  is how to tell what a type can do.
- **Only ships have names.** `xdump ship` has a `name` column; `xdump plane` and
  `xdump land` don't, so a plane or land unit can only be labeled by its type.
- **Configuration is a table too.** `xdump version *` carries every econfig key
  and option by name (see `references/running-the-server.md`).
- **Events are structured:** `xdump news` with the `news-chr` printf templates
  gives them without parsing prose. `xdump game` carries the current turn and
  `xdump updates` the schedule.
- **Presence is not.** `players` and `country` report who is connected, to
  allies always and to everyone when `opt_BLITZ` is on.

## The map grid (`map`, `bmap`)

Sectors a country has explored but does not own are in no table. `xdvisible()`
shows a sector only to its owner (`gp->own == player->cnum || player->god`),
`dump` is owner-gated too (`src/lib/commands/dump.c:497`), and what a country
has seen lives in the `player->map` and `player->bmap` byte arrays in the
`bmap` data file. `map` and `bmap` are the only way to read them.

- **Three tiers of knowledge.** Owned sectors: `xdump sect`, about 70 columns
  each. In sight now: `map`, one terrain character, owner hidden. Remembered:
  `bmap`, one terrain character. "In sight" is a halo around the country's own
  sectors whose radius scales with efficiency (`bitinit2`,
  `src/lib/subs/maps.c`). `map_char()` returns `?` for another country's sector
  unless it is water, mountain, wasteland, or unowned rural or plains.
- **The grid is a lossless rendering of those bytes.** Two ruler lines spell
  each column's x coordinate vertically, then one row per y with its label on
  both sides, then the ruler again. A blank cell is never seen, `?` is seen but
  concealed. A full 64x32 world comes back in one response (longest line 87
  bytes) with no pagination. The coordinates are in the header, so a parser
  never needs `WORLD_X`.
- **`map` with the `h` flag highlights the country's own sectors**, which in
  UTF-8 mode arrives as shift-out and shift-in around the run.
- **The ruler's sign is ambiguous.** `border()` (`border.c`) prints each x as two
  digits with the sign folded into the first (`-` for a single-digit negative,
  otherwise the tens digit of `|x|`), so a magnitude of 10 or more looks the
  same positive or negative. Rows are consecutive integers, so anchor on one
  unambiguous column (a literal dash, or `00` at x = 0) and count outward. A
  window that touches none of -9..9 can only be resolved by whether the
  magnitudes rise (positive) or fall (negative) left to right.
- **The legend is `xdump sect-chr`**: each sector type's mnemonic character
  (for example sea `.`, mountain `^`, sanctuary `s`, wasteland `\`).
- **`map` is not a pure read.** `draw_map()` calls `map_set()` and
  `writemap()`, so running it records what the country saw into its map memory
  and writes the `bmap` file. It cannot reveal anything the country was not
  entitled to see, but polling it writes to disk and changes player state.
- **Only the caller's own units appear on `map`**
  (`unit.gen.own != player->cnum && !player->god` is skipped). Enemy units come
  from `radar`, `sonar`, `lookout`, `skywatch` and `coastwatch`, each its own
  text output.

## Mailboxes

Telegrams and announcements are flat files, not database rows.

- One mailbox per country: `mailbox()` (`src/lib/common/mailbox.c:45`) builds
  `<teldir>/tel<country-number>`.
- One shared announcements file, `annfil`.
- `read` opens the caller's own mailbox; only a deity may pass a country
  argument and read someone else's. `wire` reads announcements. Both are the
  same C function, `c_read` (`src/lib/commands/rea.c`), told apart by
  `player->argp[0]`.
- Reading offers to delete: the mailbox is truncated by reopening it for
  writing. Announcements are not deleted, only marked read by advancing the
  country's `nat_annotim`.
- `reject` is how a player blocks announcements or mail from another country.

Because these are files, a telegram sent to a parked session arrives
immediately as `C_INFORM`, and one sent to a country that is not connected
waits in the file. Holding sessions open is what makes the first case the
normal one here.

## Relations

`relations_with(a, b)` is the basis of most visibility checks. The ordering
that matters in practice: `ALLIED` is the strongest, `FRIENDLY` is weaker, and
comparisons are written as `< FRIENDLY` / `!= ALLIED`. `wall` reaches only
`ALLIED` countries; `flash` needs at least `FRIENDLY` or a deity recipient.
