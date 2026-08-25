# Economy

Sector types, designations, resources, production, the distribution network,
taxes, the market, and infrastructure. This is the depth layer behind
SKILL.md's "Sectors" and "Starter command set" sections.

## Sector types (terrain)

Fixed at world creation; no command redesignates type.

| Symbol | Type | Notes |
|---|---|---|
| `.` | Sea | Ships only; no land designation is possible. |
| `^` | Mountain | Can be a capital or sanctuary; poor for food. |
| `s` | Sanctuary | Where new countries start; cannot be attacked or attack. |
| `\` | Wasteland | Contaminated ground — nothing grows, nothing much can be built. |
| `-` | Wilderness | Undeveloped land, the common early-game land type. |
| `~` | Plains | The most generally productive land type. |

## Designations (what's built there)

Set with `designate`. A sector changing designation loses efficiency and has
to rebuild it.

| Symbol | Designation | Symbol | Designation |
|---|---|---|---|
| `c` | Capital | `d` | Defense plant |
| `p` | Park | `i` | Shell industry |
| `+` | Highway | `m` | Mine |
| `)` | Radar station | `g` | Gold mine |
| `#` | Bridge head | `u` | Uranium mine |
| `=` | Bridge span | `h` | Harbor |
| `@` | Bridge tower | `w` | Warehouse |
| `b` | Bank | `*` | Airfield |
| `a` | Agribusiness | `o` | Oil field |
| `%` | Refinery | `j` | Light manufacturing |
| `k` | Heavy manufacturing | `f` | Fortress |
| `t` | Technical center | `r` | Research lab |
| `n` | Nuclear plant | `l` | Library / school |
| `e` | Enlistment center | `!` | Headquarters |

`show sect build` prints the exact cost and requirements to designate each of
these against the terrain you're standing on; `show sect stats` prints what a
fully-efficient one of each produces or provides; `show sect capabilities`
lists what a designation lets a sector do (e.g., which ones can build ships).

A few designations do something not obvious from the name alone:

- **Highway** (`+`) — cheaper to move through than other terrain.
- **Bank** (`b`) — smelts gold dust into gold bars.
- **Enlistment center** (`e`) — converts civilians to military, but itself
  needs military workforce to run.
- **Headquarters** (`!`) — builds and repairs land units, and gives a
  defensive bonus.
- **Fortress** (`f`) — fires on enemies automatically, and repairs land
  units.

## Resources and items

Fourteen items exist, shared by sectors and units:

civilians, military, shells, guns, petrol, iron ore, gold dust, gold bars,
food, oil, light construction materials, heavy construction materials,
uncompensated workers, radioactive material.

`show item` prints each item's weight and other stats. Some, like iron ore
and gold dust, are extracted from finite sector resources that deplete with
mining — `resource` and `survey` report what a sector still has left.

## Mobility

Every sector, ship, plane, and land unit has its own mobility pool that
regenerates over time and is spent on:

- movement,
- combat,
- working (production and construction),
- fortifying,
- laying or clearing mines,
- drawing supply.

A unit at zero mobility can't do any of the above until more accrues. There's
no shared pool across unit types — a sector being mobility-starved doesn't
affect a ship sitting in its harbor.

## Production

Sectors produce by converting workforce and, often, a raw resource into a
product, at a rate set by the designation's production efficiency (p.e.) —
itself a function of the sector's own efficiency (0–100%) times the
designation's base rate. `show product` prints the exact input/output ratio
for every product; `show sect stats` prints each designation's p.e. curve.
Depletable resources (ore, gold dust, oil) reduce their yield as the
underlying deposit runs down, independent of sector efficiency.

`work` assigns available workforce (a sector's **avail**, what's left after
the update's own automatic production) to a task — building up efficiency,
building infrastructure, or other manual jobs.

## Distribution network

Once things are produced, they have to move. Six commands manage this, and
they compose:

- **`distribute`** — for one sector, name a single destination sector
  (usually a warehouse or harbor) that its surplus commodities should
  automatically flow to and from.
- **`threshold`** — for one sector, set the target stock level per commodity
  that its distribution sector should try to maintain: export what's above
  it, import what's below it. A threshold of 0 doesn't take effect — it has
  to be at least 1.
- **`deliver`** — a separate, more targeted point-to-point export order
  (e.g., ship a mine's iron straight to the neighboring factory), layered on
  top of `distribute` rather than replacing it. Deliver thresholds are
  stored in multiples of 8 — a value that isn't a multiple of 8 gets rounded
  down.
- **`level`** — reports each sector's current `distribute`/`threshold`
  settings and stock levels.
- **`cutoff`** — reports each sector's current `deliver` thresholds and
  directions.
- **`route`** — traces the path goods would actually travel between two
  sectors.

**Military control** gates both ends of any transfer: mil ≥ civs/10 is
required at the source and the destination, or the transfer is refused. A
sector you nominally own but haven't garrisoned enough can silently stop
receiving or sending goods.

## Taxes and budget

Civilian population in sectors you control pays tax each update, funding your
treasury; `budget` reports income and expenses, including military upkeep. A
country that runs out of money loses the `MONEY` permission bit server-side —
several commands that cost money to run stop working until the treasury
recovers.

## Buy, sell, and the market

`buy` and `sell` trade commodities on a shared market rather than
country-to-country — post an offer, and any country (subject to relations)
can take the other side. `market` lists current standing offers. This is the
main way to acquire something your own territory can't produce, or unload a
surplus.

## Infrastructure

`improve` raises a sector's efficiency directly by spending resources on it,
faster than production alone would. `sinfrastructure` reports the
infrastructure level backing a sector's designation, which caps how much
efficiency it can hold. Generic `build` mechanics — growth and repair rules
that apply across ships, planes, land units, nukes, and bridges — are
consistent regardless of what's being built: efficiency and available
resources gate the rate, and `show <category> build` gives the exact cost
table per type.
