# The command table

`src/lib/player/empmod.c`, `struct cmndstr player_coms[]`, 183 entries. The
struct is in `include/com.h`. Each entry has the line shown as the command's
usage (`c_form`), its BTU cost (`c_cost`), the C function that runs it
(`c_addr`), flags of which only `C_MOD` exists (`c_flags`), and the permission
bits it needs (`c_permit`).

## Permission bits

`include/player.h`. A player holds a set of these; a command names the set it
requires, and `comtch` skips any command whose set is not a subset of the
player's.

| Bit | Meaning |
|---|---|
| `NONVIS` | not a visitor — "can execute common commands" |
| `SANCT` | still in sanctuary |
| `NORM` | an ordinary playing country |
| `GOD` | deity |
| `TESTING` | only set when `running_test_suite` |
| `EXEC` | may ask the client to send a batch file |
| `CAP` | has a capital |
| `MONEY` | is not broke |

`player_set_nstat()` (`src/lib/player/init_nats.c`) derives them from the
country's status, in an array that must stay parallel to `enum nat_status`
(`include/nat.h:48`):

| Status | Bits granted |
|---|---|
| `STAT_UNUSED` | none |
| `STAT_NEW` | `NONVIS` |
| `STAT_VIS` (visitor) | none |
| `STAT_SANCT` | `SANCT` `NONVIS` |
| `STAT_ACTIVE` | `NORM` `NONVIS` |
| `STAT_GOD` | `GOD` `NORM` `NONVIS` `CAP` `MONEY` |

then `MONEY` if solvent, `CAP` if active with a capital, `TESTING` under the
test suite — and finally, unconditionally for everyone:

```c
pl->nstat |= EXEC;
```

A command whose bits the player lacks is simply absent, so the reply is the
same as for a word that names no command: `"move" is not a legal command`
(`src/lib/player/dispatch.c:76`). That one message covers a country in
sanctuary typing any `NORM` command, a broke country typing `build` or
`explore` (`MONEY`), and a country without a working capital typing `spy`
(`CAP`). `list` marks `MONEY` commands with `$` and `CAP` commands with `c`.

That last line is why `execute` is the one command a player can reach that has
nothing to do with the game. Nesting is prevented by clearing `EXEC` inside a
batch block, not by withholding it.

## How the 183 split

| Requires | Count | Reachable by a playing country? |
|---|---|---|
| `NORM` | 65 | yes |
| `NORM + MONEY + CAP` | 36 | yes |
| `NORM + CAP` | 34 | yes |
| nothing | 25 | yes, and by a visitor |
| `GOD` | 14 | **no** |
| `NONVIS` | 6 | yes |
| `EXEC` | 1 | yes (`execute`) |
| `SANCT` | 1 | only in sanctuary (`break`) |
| `TESTING` | 1 | no (`__cmd`) |

The 14 deity commands are `add`, `disable`, `edit`, `enable`, `force`, `give`,
`newcap`, `peek`, `reload`, `setresource`, `setsector`, `shutdown`,
`swapsector`, `turn`. A player session cannot see any of them, so nothing
outside Empire needs to block them. Anything the app needs from that set has to
run in a **deity session** — the gateway opens one on demand (`deity: true`),
and no player input ever reaches it.

A country made by `add` has status `STAT_NEW`, which grants only `NONVIS`, so
it cannot use any `NORM` command until `newcap` gives it a capital and its
status is sanctuary or active; see `references/running-the-server.md`.
`turn off|on` and `disable|enable` are the deity pause controls described
there.

## Abbreviation

`comtch` matches by prefix, with an exact match winning outright. Ambiguous
prefixes return `M_NOTUNIQUE` and print "is ambiguous".

The shortest form that works **depends on which commands the player can see**,
because `comtch` filters by permission bits before it compares. A playing
country sees 166 of the 183 — the deity and testing commands are invisible — so
some prefixes are shorter for a player than the full table would suggest.
Compute minimums against the visible set; the full table gives longer answers
and would let a valid abbreviation slip past a name check.

Extract name-and-permission pairs first. This pipeline is tested against 4.4.1
and yields 183 lines; if the histogram below does not come back, the extraction
is dropping entries rather than the table having changed.

```bash
cd <empserver checkout>
awk '/^    \{"/,/\},$/' src/lib/player/empmod.c | tr '\n' ' ' | sed 's/}, /},\n/g' \
  | sed -E 's/^ *\{"([^" ]+).*,([^,]*)\},$/\1\t\2/' | sed 's/ //g' > perms.txt

cut -f2 perms.txt | sort | uniq -c | sort -rn
#  65 NORM / 36 NORM+MONEY+CAP / 34 NORM+CAP / 25 0
#  14 GOD / 6 NONVIS / 1 each TESTING, SANCT, EXEC

# then compute minimum prefixes over what an active country can see
awk -F'\t' '$2!="GOD" && $2!="TESTING" && $2!="SANCT" {print $1}' perms.txt | sort -u
```

Known values, all verified against 4.4.1: `x` → `xdump`, `ap` → `apropos`,
`wa` → `wall`, `ec` → `echo`, `ch` → `change`, `ann` → `announce`,
`tel` → `telegram`, `fla` → `flash`, `nam` → `name`, `cou` → `country`,
`play` → `players`.

## Commands whose source touches the filesystem

The complete list, from grepping `src/lib/commands/` for `fopen`, `unlink`,
`creat`, `system` and the `exec` family. There is nothing else.

| Command | What it opens | Reachable by a player? |
|---|---|---|
| `info` | `<infodir>/<topic>` | yes |
| `apropos` | every file in `<infodir>`, scanned line by line | no: the gateway answers it |
| `read` / `wire` | the caller's own mailbox, or `annfil` | yes |
| `turn` | writes the login message file | no (`GOD`) |
| `reload` | reopens the journal and log | no (`GOD`) |

`info` is safe against path traversal by construction: it keeps only the part
after the last `/` in the topic name, then rejects anything that is not a
regular file (`S_ISREG`), so a directory or device cannot be read either.

`apropos` is the most expensive command in the table per keystroke — it opens
and scans the whole info directory, and costs 0 BTUs. The gateway answers it
itself (D-84).

## Commands with effects outside the game

- **`execute`** (`EXEC`, 0 BTU) — asks the *client* for a file. See
  `references/protocol.md`; the gateway refuses it.
- **`xdump`** (no bits, 0 BTU) — dumps a whole table in a machine-readable
  form. Abbreviates to `x`. Restricted to the player's own view; see
  `references/country-data.md`.
- **`apropos`** (no bits, 0 BTU) — see above.
- **`echo`** (no bits, 0 BTU) — prints its argument back to the caller and
  nowhere else (`src/lib/commands/echo.c`). Harmless.
- **`announce`, `telegram`, `pray`** (all `c_telegram`, 0 BTU) — write
  free-form text other players read. `announce` reaches everyone.
- **`wall`, `flash`** (`src/lib/commands/flash.c`, 0 BTU) — real-time messages
  to connected players. Both narrow the audience by the *recipient's*
  declaration toward the sender: `flash` needs the recipient to have declared
  the sender `FRIENDLY` or better (or be a deity), `wall` reaches only those
  who have declared the sender `ALLIED`, and both skip anyone with the `flash`
  flag off. `reject` is the in-game block for announcements and mail.
- The gateway intercepts all six of `telegram`, `announce`, `flash`, `wall`,
  `wire` and `pray` (D-40) and answers with a pointer to the play page's
  Messages pane, because free text between players is stored in Rails where
  it can be moderated. `read` still passes through: with `telegram` caught,
  Empire's mailbox holds only the notices the server writes itself.
- **`change`** (`NONVIS`, `src/lib/commands/chan.c`) — rewrites the country
  name or the password. `change country` costs 254 BTUs and asks for
  confirmation, but only for a `STAT_ACTIVE` country outside BLITZ;
  `change representative` costs nothing and confirms nothing. Both break the
  link between Empire and the app's `countries` row, so the gateway intercepts
  the whole command.
- **`players`, `country`** — report who is connected. The gateway intercepts
  both, because parking sessions open makes Empire's answer untrue.

## Routes for ships

These rules differ from `move`'s, and from what the command names suggest
(`src/lib/commands/best.c`, `src/lib/subs/unitsub.c`, `src/lib/subs/shpsub.c`):

- **`bestpath` can't route a ship.** It uses land movement rules (`MOB_MOVE`) and
  skips any sector the player doesn't own.
- **Only `navigate` finds a sea route (`MOB_SAIL`), and it moves the ship as it
  does.** No free command previews one.
- **Unknown sectors count as open water.** `cost_sail` lets a route enter a
  sector the player owns or is allied with if its type is navigable, and any
  other sector only if the player's `bmap` shows it as sea or blank.
- **A ship pays the same mobility per sector** (`shp_mobcost` takes only the
  ship), so the route with the fewest steps is also the cheapest.
- **The flagship is the first selected ship able to navigate** (`shp_sel`,
  `shp_may_nav`). Selected ships in another sector stay behind.
- **A failed step ends the path, not the command.** Empire prints `can't go to
  x,y`, discards the remaining letters and prompts for a new path with
  `<mobility:mobility: x,y>`, which gives the flagship's sector. A path with no
  final `h` also ends at that prompt.

## Return codes

`RET_OK`, `RET_FAIL`, `RET_SYN`. `RET_SYN` makes `dispatch` print
`Usage: <c_form>`, so a caller can detect a refused command by matching
`/\AUsage: /` rather than reading the prose above it — which is where the
actual reason is printed.
