# Economy

Sector types, designations, resources, production, the distribution network,
taxes, the market, and infrastructure. This is the depth layer behind
SKILL.md's "Sectors" and "Starter command set" sections.

## Fixed sector types

Every sector type sits on one of five underlying terrains: sea, mountain,
wasteland, plains, or wilderness. `designate` only changes a sector to
another type on the same terrain, and only a deity can designate into or out
of a fixed type, so for a player these never change:

| Symbol | Type | Notes |
|---|---|---|
| `.` | Sea | Ships only; land units cross it by bridge. |
| `^` | Mountain | Costly to move through; holds a tenth of the usual population; produces gold dust like a gold mine. Can serve as a capital in a pinch (`capital`), but generates very few BTUs. |
| `~` | Plains | Holds a tenth of the usual population; produces nothing. |
| `\` | Wasteland | Left by a nuclear blast. Uninhabitable forever. |
| `s` | Sanctuary | A new country's two starting sectors (on wilderness). Nobody can attack them; `break` turns them into capitals. |

`-` **Wilderness** is the starting state of most land, and every designation
below is built on it.

## Designations (what's built there)

Set with `designate`. Under 5% efficiency the change is immediate; above
that the old designation is torn down at the next updates before the new one
starts building from 0% (SKILL.md § Sectors). Harbors and bridge heads must
border water.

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

`show sect build` prints what it costs to bring each designation from 0 to
100% (lcm, hcm, labor and money), its upkeep, and the cost of each kind of
infrastructure; `show sect stats` prints what a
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

Two `census` columns describe a sector's labor, and neither is the `work`
command:

- **work** — the percentage of the sector's people working. It drops to 0
  when the sector starves and recovers by 7–21 points an update once
  everyone is fed again. A sector whose work is under 100 won't export
  civilians (see Distribution network).
- **avail** — labor left over at the update for construction: raising the
  sector's own efficiency, and building or repairing ships, planes, land units
  and nukes there.

The `work` *command* is something else: an engineer land unit spends its own
mobility to raise a sector's efficiency directly (6 mobility per 1% at 100%
unit efficiency).

### Production chains: what each product needs and where it comes from

Raw materials are consumed from the producing sector's own stock, so each one
has to be mined there or delivered in (see Distribution network below).
Amounts per unit made, from `show product` (the in-game table is
authoritative):

| Product | Made by (designation) | Needs per unit |
|---|---|---|
| iron ore | mine `m` | nothing (digs the sector's ore) |
| gold dust | gold mine `g` | nothing |
| oil | oil field `o` | nothing |
| food | agribusiness `a` | nothing |
| lcm (light construction materials) | light manufacturing `j` | 1 iron |
| hcm (heavy construction materials) | heavy manufacturing `k` | 2 iron |
| petrol | refinery `%` | 1 oil |
| shells | shell industry `i` | 2 lcm, 1 hcm |
| guns | defense plant `d` | 1 oil, 5 lcm, 10 hcm |
| gold bars | bank `b` | 5 gold dust |
| technology | technical center `t` | 1 gold dust, 5 oil, 10 lcm, plus $300 |
| research (listed as `medical` in `show product`) | research lab `r` | 1 gold dust, 5 oil, 10 lcm, plus $90 |
| education | library / school `l` | 1 lcm, plus $9 |
| happiness | park `p` | 1 lcm, plus $9 |

So a technical center needs three separate supply lines: gold dust (from
gold mines), oil (from oil fields), and lcm (from light manufacturing, which
itself eats iron from mines). The center produces nothing while any of the
three is missing. Its update telegram says how many "technological
breakthroughs" it made. Ships, planes and buildings are built from lcm, hcm,
workers and money, not directly from iron.

## Distribution network

Once things are produced, they have to move. Six commands manage this, and
they compose:

- **`distribute <SECTS> <DISTSECT>`** — name the one sector (its
  *distribution sector*; usually a warehouse, but any sector you own works)
  that the listed sectors trade goods with. A new `distribute` replaces the
  old one; `distribute <SECTS> .` clears it. The reply shows the mobility
  cost of the cheapest path, which must run entirely through sectors you own.
- **`threshold <ITEM> <SECTS> <NUMBER>`** — the stock level the sector tries
  to keep of one item. The same number is a floor and a ceiling: below it the
  sector imports from its distribution sector, above it the sector exports
  the excess. A threshold of 0 doesn't take effect — it has to be at least 1.
  Items by letter: `c` civilians, `m` military, `u` uncompensated workers,
  `f` food, `s` shells, `g` guns, `p` planes, `i` iron ore, `d` gold dust,
  `b` gold bars, `o` oil, `l` lcm, `h` hcm, `r` radioactive material.
  Civilians, military and uncompensated workers distribute like any other
  item, with extra limits on civilians: the distribution sector never ships
  out its last civilian (or its last military, if it has no civilians); a
  sector whose `work` value (a `census` column) is under 100 does not export
  civilians; and civilians in or to a conquered sector do not move at all.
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

**Order at the update.** Distribution is one of the last things an update
does, after growth, production and delivery. Every sector with a distribution
sector first exports its excess (scanning left to right, top to bottom), then
every sector imports what it is short of in the same scan order. A sector
that has no distribution sector of its own, but is named by others, is a pool
they draw from; it exports nothing. Mobility for sending *to* the
distribution sector is paid by the sender, and for taking goods *from* it by
the distribution sector.

**Patterns.**
- *Hub pool:* make the stockpile sector (say a mine, or a warehouse) the
  distribution sector for everything else, and give each consumer a
  threshold. Each consumer then draws straight from the pool, independent of
  the other consumers.
- *Feeding a factory:* give the factory a `distribute` to the pool and a
  threshold on each input it needs (for a technical center: `d`, `o`, `l`).
- *Staffing a sector:* give an enlistment center (or any sector that needs
  workers) a `distribute` to a populous sector and a threshold on `c`; the
  populous sector must keep military ≥ civs/10 to export.

**Military control** gates a transfer: mil ≥ civs/10 (military in land units
counts; efficient security units count double) is required in a sector to
export from it, and in the distribution sector to import from it. A sector
you nominally own but haven't garrisoned enough can silently stop sending or
receiving goods.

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

Each sector has three infrastructure ratings of its own, separate from its
efficiency: **road** and **rail** (which lower the mobility cost of moving
goods and units through it) and **defense** (which makes it harder to
take). `improve <road|rail|defense> <SECTS> <NUMBER>` raises one, spending
lcm, hcm, mobility and money. Infrastructure survives redesignation and falls
only when the sector takes damage. `sinfrastructure` reports all three.
Generic `build` mechanics — growth and repair rules
that apply across ships, planes, land units, nukes, and bridges — are
consistent regardless of what's being built: efficiency and available
resources gate the rate, and `show <category> build` gives the exact cost
table per type.
