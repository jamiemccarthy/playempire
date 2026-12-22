# Glossary

Empire has fifty years of vocabulary, much of it abbreviated and none of it
obvious. This is the subset that comes up when working on this system.

**Empire documents itself.** `info/` in the empserver tree holds 244 pages, one
per command plus 62 concept pages (the capitalised filenames). Each starts with
a `.NA` line carrying a one-line description, so the whole index is:

```bash
for f in info/*.t; do
  echo "$(basename $f .t) — $(grep -m1 '^\.NA' $f | sed 's/^\.NA *//')"
done
```

The markup is troff-ish: `.s1` is a blank line, `\*Q` and `\*U` are open and
close quotes, `.EX` and `.NF`/`.FI` bracket examples.

---

# Player-side terms

**avail** — a sector's available workforce for "other things" (`sct_avail`,
`include/sect.h:67`), left over after the update's own production.

**BLITZ** — a server option for fast games. It changes several rules at once:
BTUs reset to maximum instead of running out, `players` and `country` show
everything to everyone, and the `sanc` login command works. Check `opt_BLITZ`
before assuming any BTU or visibility behavior.

> The BTU rule is literal, not just generous: `dispatch()`
> (`src/lib/player/dispatch.c:82-89`) resets `nat_btu` to `max_btus` the
> instant a command's cost would exceed it, rather than refusing the command —
> so under `opt_BLITZ`, BTU is never actually a limit. **Mobility is untouched
> by this option** — it isn't reset anywhere `opt_BLITZ` is checked, so
> movement and combat stay paced by the update (see **mobility**, **update**)
> even in a blitz game.
>
> Don't confuse the **option** with a **blitz schedule** — an update cadence
> like `every 10 minutes` in the `schedule` file (`doc/schedule`). They're
> independent settings commonly paired together, not the same knob: a game can
> run a blitz schedule with the option off (real BTU limits, fast updates) or
> the option on with a normal schedule (infinite BTU, ordinary pace).

**BTU (Bureaucratic Time Unit)** — the rationing currency. Most commands cost
some; `list` shows how many. Capped at `max_btus` (640 by default). Accrued from
the number of civilians in your capital — **no capital means no BTUs at all**.
The rate is `etu × civilians (at most 1000) × capital efficiency × work% ×
btu_build_rate (0.0012)` (`accrued_btus`, `src/lib/common/btu.c`), so a full
100% capital earns about 7,200 in a 60-ETU update, far over the cap: in
practice a healthy capital refills a country to `max_btus` every update.

> Granted in exactly two places: at login (`src/lib/player/init_nats.c:57`) and
> at the update (`src/lib/update/nat.c:139`). Because the gateway parks sessions
> open indefinitely, a player's session never re-logs-in, so **the only BTU
> grant a parked country ever gets is the update one**. Deities and visitors are
> topped up to `max_btus` unconditionally (`src/lib/common/btu.c`).

**capital / in flux** — the sector BTUs and several other things are measured
from. A country is "in flux" when it has no working capital: the sector is not
owned by it, is not a capital, mountain or sanctuary, or the capital was sacked
(`influx()`, `src/lib/common/nat.c`). `newcap` is the deity command that places
one.

**che** — guerrillas. Civilians left behind in a captured sector who sabotage
the occupier, and are notoriously hard to clear: `info Guerrilla` calls them
"hardier than cockroaches".

**civ / uw / mil** — civilians, unfree workers, military. The three
population items. Civilians pay taxes and have a loyalty; unfree workers are
people who have been enslaved, most often conquered civilians put through
`convert`, and pay about a fifth of a civilian's tax; military costs money to
maintain. Game images built before empserver-docker 7537e7ed name the `u`
item "uncompensated workers", and a game keeps the image it was created with.

**commodity / item** — the fourteen things a sector or unit can hold
(`enum i_type`, `include/item.h:53`): civilians, military, shells, guns, petrol,
iron ore, gold dust, gold bars, food, oil, light construction materials, heavy
construction materials, unfree workers, radioactive material. The names
double as selectors in conditions, so `?food>100` works.

**deity** — the administrator, country number 0, conventionally named POGO.
Holds the `GOD` permission bit, sees every field, pays no BTUs, and is exempt
from the daily time limit.

**designation** — what a sector is set to be (`sct_type`): mine, harbour,
capital, agribusiness and so on. The `designate` command sets it, and a sector
takes time to change over.

**education / happiness / research / technology** — the four national levels
(`nat_level[]`), each recalculated at every update. Technology gates what you
can build; research limits sector population and plague (when those options
are on); education scales how much technology and research your sectors
produce; happiness stops your civilians revolting.

**ETL (Elapsed Time Limit)** — the number of minutes per day a country may be
logged in, reset at midnight. Shown as the first number in the command prompt.
The limit is `m_m_p_d`, which defaults to **1440** — a full day, so effectively
no limit. Exceeding it refuses commands with "Max minutes per day limit
exceeded" (`src/lib/player/empdis.c:249`); deities and visitors are exempt.

> Parked sessions accrue elapsed time continuously. At the default this never
> matters, but lowering `m_m_p_d` would start killing web sessions.

**ETU (Empire Time Unit)** — the game clock's second. There is always the same
number of ETUs between updates (`etu_per_update`, 60 by default); they stretch
or contract if the update schedule moves. Growth, production and eating are all
priced per ETU.

**fallout** — lingering damage after a nuclear strike. See `info Fallout`.

**fertility** — a sector's capacity to grow food, independent of what is
currently planted.

**flash / wall** — real-time chat. `flash` goes to one country and needs that
country to have declared the sender at least `FRIENDLY` (or be a deity);
`wall` broadcasts to connected countries that have declared the sender
`ALLIED`. Relations are one-directional, so the sender's own declaration
doesn't matter. Playempire's gateway intercepts both (D-40). Both skip anyone with the `flash` flag off.
Delivery filtering is all in `sendmessage`, `src/lib/commands/flash.c`. Costs
0 BTU (`empmod.c`), like `telegram`/`announcement` below — never throttled by
the BTU budget.

**mobility** — the per-unit budget for moving, working, and fighting. Sectors,
ships, planes and land units each hold their own mobility and spend it on
actions, including `attack`/`assault` (`src/lib/subs/attsub.c`). Unlike BTU,
it is granted in exactly one place: **mobility regeneration**, the last step
of the **update** — never continuously, and never reset by the `BLITZ`
option. A unit that spends its mobility is done until the next update,
regardless of how many BTUs its country has.

**p.e. (production efficiency)** — a multiplier that scales a level's growth
down as population grows, spelled out in `info/Education.t`. Education p.e. is
`civilians-per-graduate ÷ total civilian population`, so a big country converts
the same class of graduates into a smaller level rise.

**plague** — disease that kills population, more likely at high population and
low research. Disabled by the `NO_PLAGUE` option.

**realm** — a saved named rectangle of coordinates, so a frequently used area
can be typed as `#1` instead of `4:12,7:15`. Per country; the `realm` command
manages them.

**relations** — `AT_WAR`, `HOSTILE`, `NEUTRAL`, `FRIENDLY`, `ALLIED`, in that
order (`include/nat.h:122`). Comparisons rely on the ordering, so they are
written as `< FRIENDLY` or `!= ALLIED`. Relations are one-directional: what you
declare about someone is not what they declare about you.

**sanctuary** — the protected state a new country starts in (`STAT_SANCT`). You
cannot be attacked and cannot attack. The status grants `SANCT` and `NONVIS`
but not `NORM`, so most commands are refused as not legal; no BTUs accrue
(`grant_btus` needs `STAT_ACTIVE`, `src/lib/common/btu.c`); and the update
skips sanctuary sectors, so nothing there works, eats or grows
(`src/lib/update/sect.c`, `prepare.c`). `break` leaves it, permanently, and
moves the country to `STAT_ACTIVE`.

**sector** — one square of the world, the fundamental unit of territory. A
country's whole economy is sectors, their designations and their contents.

**selector / condition** — a named field usable in a query. `census * ?owner=3`
reads "every sector where the selector `owner` equals 3". Conditions chain with
`&`. `info Selector` lists the player-visible ones; the C table is
`src/lib/common/nsc.c`.

**SECTS argument** — the range syntax, `lox:hix,loy:hiy ?cond&cond`. So
`1:5,1:5 ?des=m` means "sectors in that rectangle that are mines". Documented in
`info Syntax`.

**tech factor** — the multiplier your technology level gives to combat and
production, shown by `version` and `nation`.

**telegram / announcement** — mail. A telegram goes to named countries, an
announcement to everybody. Both are flat files, both are written with the same
command function, and `reject` is how a player blocks either from a given
country. Playempire's gateway intercepts both commands (D-40); players write
to each other through the play page, and Empire's mailbox carries only the
server's own notices. Costs 0 BTU (`empmod.c`) — sending mail never competes with a
country's BTU budget.

**update** — the periodic tick where production, growth, eating, level
recalculation, and finally **mobility regeneration** all happen, in that fixed
order. `info Update-sequence` gives the exact order, which matters because
later steps see the results of earlier ones. It is also the only place a
parked session's BTU gets topped up (see **BTU**) and the only place mobility
gets granted at all (see **mobility**) — so how often a game updates directly
bounds how often either resource replenishes.

---

# Programmer-side terms

**`argp` / `comtail` / `condarg`** — the parsed command line on `struct player`
(`include/player.h`). `argp[0]` is the command word itself, which is how
commands sharing one C function tell themselves apart (`announce`, `telegram`
and `pray` are all `c_telegram`). `comtail[n]` points at the rest of the raw
line from argument *n* on, which is how `wall` gets a whole message rather than
one word. `condarg` holds the `?cond` part.

**`castr`** — a selector descriptor: name, offset into the record, type, and the
flags `NSC_DEITY` (deity only) and `CA_DUMP` / `CA_DUMP_NONE` (whether `xdump`
includes it). Tables live in `src/lib/common/nsc.c`.

**`CANT_HAPPEN(expr)`** — Empire's assertion (`include/misc.h:67`). It logs and
**keeps going**, returning true so the caller can recover, rather than aborting.
`CANT_REACH()` is the no-expression form. Seeing one in a log means an internal
invariant broke, not that the process died.

**`cmndstr`** — a command table entry: form string, BTU cost, function pointer,
flags, permission bits. See `references/commands.md`.

**`comtch` / `mineq`** — command lookup. `mineq` compares one word against a
command's form string and returns `ME_EXACT`, `ME_PARTIAL` or `ME_MISMATCH`;
`comtch` walks the table, skipping commands the player lacks bits for, and
returns the index or `M_NOTFOUND` / `M_NOTUNIQUE` / `M_IGNORE`. An exact match
wins immediately, even if it is also a prefix of something else.

**coordinates** — the world is a wrapped grid. Every country sees its own
origin as 0,0 unless `players_at_00` is set, so **the same sector has a
different name for each player**. `xyas()` converts absolute coordinates to a
given country's view; anything printed to a player must go through it.

**`econfig` / `optlist` / `opt_*`** — server configuration. The `econfig` file
sets the values declared in `include/optlist.h`; compiled-in defaults are in
`src/lib/global/constants.c`. Options appear in code as `opt_BLITZ`,
`opt_HIDDEN` and so on, and change game rules, so check them before assuming
behavior.

**`EF_*` / `empfile`** — the table identifiers. `EF_SECTOR`, `EF_SHIP`,
`EF_NATION`, `EF_COUNTRY` and the rest index `empfile[]`
(`src/lib/common/filetable.c`), which names each table's file, record size and
selector table. `ef_byname()` resolves the name a player types in `xdump`.

**`empth`** — Empire's own thread abstraction, over pthreads or Windows
threads. One thread per connected player, cooperatively scheduled. Relevant
mostly because it explains why the server can block in the middle of a command
waiting for an argument.

**`getsect` / `putsect`, `getnatp` / `putnat`** — the read/write pair for each
record type. `getnatp` returns a pointer into a cache, so mutating it and then
calling `putnat` is the normal write path.

**`influx()`** — "is this country without a working capital", not "is it in
flux" in any everyday sense (`src/lib/common/nat.c`).

**`natid`** — `unsigned char` (`include/types.h:36`). A country number, 0-99.
Not a pointer, not an index into anything but the nation file.

**`natstr` / `sctstr` / `shpstr` / `plnstr` / `lndstr`** — the record structs
for nation, sector, ship, plane and land unit. Field prefixes match: `nat_`,
`sct_`, `shp_`, `pln_`, `lnd_`.

**`nstr_item` / `snxtitem` / `nxtitem`** — the iterator over a selection.
`snxtitem(&ni, EF_SHIP, argp[1], NULL)` parses whatever the player typed as a
ship range, and `nxtitem(&ni, &ship)` then yields each matching record. This is
why one `name * Fleet` renames every ship in a single command.

**`player`** — the per-session struct (`include/player.h`). Fields worth
knowing: `cnum` (country number), `nstat` (permission bits), `god` (is deity),
`owner` (does the current country own the record just fetched — checked inside
iteration loops), `combuf` (raw input), `curid` (the protocol ID of the line
being printed).

**`pr` / `pr_id` / `uprnf`** — output. `pr()` writes ordinary output
(`C_DATA`) to the current player; `pr_id()` writes with an explicit protocol
ID; `uprnf()` writes UTF-8 text that may need re-encoding for an ASCII session.
`pr_flash()` writes to a *different* player's session, which is how `flash` and
`wall` reach anyone.

**`RET_OK` / `RET_FAIL` / `RET_SYN`** — command return codes. `RET_SYN` makes
`dispatch` print `Usage: ` plus the command's own form string, which is the
machine-detectable signal that a command was rejected.

**`xdinit` / `xd->divine`** — `xdump` state. `divine` is true only for a deity
and is what gates `NSC_DEITY` fields (`src/lib/common/xdump.c:98`, `:245`,
`:290`).
