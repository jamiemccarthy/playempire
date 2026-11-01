---
name: how-to-play-empire
description: >
  How to actually play Empire, from zero — the world, the coordinate system,
  a country's economy, and the commands a new player needs for a first
  session and for ordinary play afterward. Load this when playing a country,
  answering a player's question about game mechanics, or drafting
  player-facing documentation about how the game works. This is the
  player's-eye view: what a sector, a BTU, or a designation means to someone
  typing commands. For the server internals, the command table's permission
  bits, the wire protocol, or anything about the gateway process, load the
  `empire-server` skill instead — this skill cross-links to it rather than
  repeating it. Tactics and strategy (how to win a war, when to attack, how
  to read an opponent) are deliberately out of scope; this skill stops at
  "here's what a fact means and what unit does what."
---

# How to play Empire

Empire is a persistent strategy game: one shared world, all countries playing
at once in real time, advancing on a clock rather than in turns. There's no
tutorial and no campaign — a new country starts with two sectors and has to
build an economy, a military, and a foreign policy out of it, one command at a
time. Fifty years of players have produced fifty years of jargon, and the
game's own `info` pages read like manpages written by insiders for insiders.
This skill is the alternative: a straight path from "never seen this game" to
"can play a passable game," in the order a first session actually needs it.

**Scope.** This is about the game as a player experiences it — what things
mean, what commands do, how to read the output. It teaches enough about
combat, production, and diplomacy to make sound day-to-day decisions, and
stops there: it does not teach war strategy, opening theory, or how to
out-think an opponent. It does not cover the server internals, the gateway,
or anything below the command line a player types — that's the
`empire-server` skill.

## The world

The world is a grid of hexagonal sectors. Every sector has a **sector type**,
shown on the map as one character. Most land starts as wilderness (`-`), and
an owner turns wilderness into something useful with the `designate` command:
a capital (`c`), a mine (`m`), a harbor (`h`), an airfield (`*`), and two
dozen more (the full list is in `references/economy.md`). Choosing a sector's
type this way is called *designating* it, and the type it was given is its
*designation*.

A few types are fixed: no player command can designate a sector into them or
out of them.

| Type | What it is |
|---|---|
| sea (`.`) | Ships only; land units cross it by bridge. |
| mountain (`^`) | Expensive to move through, holds a tenth of the usual population, and produces gold dust. |
| plains (`~`) | Holds a tenth of the usual population and produces nothing. |
| wasteland (`\`) | What a nuclear blast leaves. Uninhabitable for good. |
| sanctuary (`s`) | A new country's starting land. Nobody can attack it; `break` turns it into capitals. |

A designation takes time to change: a sector that is already built up has to
be torn down over the next update or two before the new type takes over (see
Sectors, below).

**Coordinates are per-country.** There's no single "true" grid reference —
each country sees the world from its own origin, normally its first capital
at `0,0` (the `origin` command moves it). The same physical sector has a
different name for every player looking at it. Not every `x,y` pair is a
sector, either — only ones where `x+y` is even exist, a side effect of
squashing the hex grid onto a rectangular coordinate system.

**Movement** uses six direction letters, laid out for a hex grid — there's no
plain north/south, only up/down paired with left/right — plus two more:

```
y    u
 \  /
g -- -- j
 /  \
b    n
```

| Key | Direction / action |
|---|---|
| `y` | up-left |
| `u` | up-right |
| `g` | left |
| `j` | right |
| `b` | down-left |
| `n` | down-right |
| `h` | halt (end of movement) |
| `v` | view current sector |
| `m` | map around the current sector |

`map` draws the area around a location; `sect` shows one sector's full
detail.

## Your first session

A new country starts with **two sanctuary sectors**, side by side, holding
1,000 civilians, 55 military and 75 uncompensated workers each. In
sanctuary nobody can attack you, and nothing happens either: your people
don't eat, work or grow, and the commands that develop a country refuse to
run. `break` ends sanctuary for good and turns both sanctuaries into capitals.
Only one capital is active at a time (the first one, unless you switch with
the `capital` command), so a common opening is to redesignate the other one
right away. There's no going back from `break`, so it is the one command worth
pausing on before you type it.

After breaking:

1. **`census`** — lists your sectors and their contents. Right after `break`
   this is just your two capitals, but it's the command you'll run constantly
   afterward to see what you own and what's in it.
2. **`map`** — draws the sectors around a location so you can see what's
   nearby: open land to expand into, water, mountains.
3. **`explore`** — moves civilians or military out of a sector you own along
   a path, into unowned land, and claims the sector where they stop. It costs
   the starting sector's mobility. This is how territory grows early on.
4. **`designate`** — sets what a sector you own is *for* (see Sectors,
   below). Newly explored land is wilderness, which produces nothing;
   designating it a mine, an agribusiness (food), or another working type is
   what makes it start earning.
5. **`sect`** — the detail view of one sector: designation, efficiency,
   population, and stockpiles. Use this to check on a specific place
   `census` only summarized.

That's enough to leave sanctuary, see what you have, claim more land, and
start pointing sectors at something productive. The rest of this skill fills
in the concepts behind those five commands.

## Specifying sectors and units

Every command above took a single coordinate, but most commands accept more
than one sector or unit at a time:

| Form | Means | Example |
|---|---|---|
| `x,y` | One sector or unit | `census 2,4` |
| `x1:x2,y1:y2` | A rectangle of sectors | `census -3:3,-3:3` |
| `@x,y:dist` | Every sector within `dist` steps of `x,y` | `census @0,0:5` |
| `*` | Every sector or unit the command applies to | `census *` |

`references/syntax-basics.md` has worked examples of each. Beyond these
four, `references/syntax-advanced.md` covers numbered realms (`#1`),
unit-number lists (`3/7/12`), fleet/army/wing group letters, and
**selectors** — a filter condition (`?des=h&mil<5`) appended to narrow any of
the above down to matching sectors or units.

## Sectors: type, designation, and efficiency

Wilderness can be designated as any working type except a harbor or bridge
head, which also need to border water. A designated sector can be
redesignated to another working type later, but never into or out of the
fixed types above. What each designation produces is in
`references/economy.md`.

**Efficiency** is a 0–100% rating that a sector builds up at each update,
and it scales nearly everything the designation does. **A sector produces
nothing at all below 60% efficiency**; from 60% up, output scales with
efficiency, so a mine at 80% produces four-fifths of what it would at 100%.
Building it up
costs money, uses the sector's spare labor (the **avail** column of
`census`), and for some designations uses construction materials. It
doesn't fall from neglect; combat and bombing damage it, and redesignating
tears it down. A sector under 5% efficiency changes type at once and starts
at 0%. Above that, the old designation is torn down over the following
updates (about four times faster than building it) before the new one starts
from 0%. `show sect build` prints what each designation costs to build.

## People: civ, mil, uw

Every sector's population is one of three items:

- **civ** — civilians. They pay taxes, work, and grow, and their loyalty
  depends on your country's happiness level (see
  `references/nation-levels.md`).
- **mil** — military. They cost ten times what a civilian pays in tax. In a
  sector you *conquered*, they also hold it down: with too few military
  there, the sector won't send or receive goods by distribution, and
  disloyal civilians may revolt. Sectors you founded yourself need no
  garrison for this.
- **uw** — uncompensated workers. They work and eat like civilians and pay
  about a fifth of a civilian's tax.

## Mobility, BTUs, and ETL — the three budgets

Three separate resources limit what you can do, and new players often
conflate them:

- **Mobility** is a per-holder budget — every sector, ship, plane, and land
  unit holds its own and spends it on moving things, fighting, fortifying,
  and the like. A sector's mobility pays for moving goods and people out of
  it, including by `explore` and distribution; producing goods costs none.
  Each holder gains 1 per ETU (ships 1.5) up to 127, granted at the update
  (unless the game turns on `MOB_ACCESS`, which this deployment doesn't). Run
  out on one unit mid-session and it's stuck until the next update, no matter
  how much else you have.
- **BTUs (Bureaucratic Time Units)** are a per-country budget that most
  *commands* cost — 1 for `move` or `designate`, 3 for `attack`, 0 for
  looking at things. It's Empire's throttle on how much you, the player, can
  issue in a session. They're generated by your active capital's civilians;
  `list` shows what each command costs.
- **ETL (Elapsed Time Limit)** is a per-country cap on minutes logged in per
  day.

The exact generation formulas, caps, and a gateway-specific nuance about how
this deployment's parked sessions accrue BTUs and ETL differently from a
normal client both live in the `empire-server` skill's glossary — load that
for the numbers. What matters for play: don't panic if a command refuses for
lack of BTUs, and don't expect to grind indefinitely in one sitting.

Talking has none of these limits — `telegram`, `announce`, `flash`, and
`wall` all cost 0 BTU and no mobility, so diplomacy and trash talk happen in
real time as fast as you can type, whatever state your BTUs or mobility are
in.

**A `BLITZ` game only fixes one of the three.** The server's `BLITZ` option
(distinct from an update schedule that just runs fast — see the
`empire-server` skill's glossary) refills your BTUs whenever a command would
run you short, but mobility is a separate budget the option doesn't touch. So
two players can attack each other as fast as they can type only up to
whatever mobility their units currently have; once that's spent, further
attacks with those units wait for the next update regardless of BTUs or
typing speed.

## Food and survival

Whether people eat at all is a game option. With `NOFOOD` on, nobody needs
food and starvation never happens; it is **on by default in this deployment's
games**, and `version` says which way a game is set.

In a game with food, every civilian, soldier and uncompensated worker in a
sector eats at each update, out of food grown by agribusinesses (`a`) and
moved to where it's needed. A sector short of food first spends half its
labor growing emergency rations; if that still isn't enough, people starve —
uncompensated workers first, then civilians, then military, up to half the
sector's people. Starving also drops the sector's work percentage to 0, so it
produces almost nothing for several updates afterward. Keep an eye on food
stockpiles the way you'd keep an eye on money — running out isn't a warning,
it's already the loss. Run `starvation` to see which sectors are headed for
trouble before an update hits, rather than waiting for a stockpile to show
zero. `references/nation-levels.md` has the exact rates.

## Game options differ — check `version`

A game's deity can switch whole mechanics on or off, and this deployment's
games are set up differently from the source defaults on a few. As of
2026-11-01 (from `config/empire/econfig.erb` and `app/services/game_options.rb`
in this repo; the in-game `version` command is authoritative for a
particular game):

| Option | This deployment | Effect |
|---|---|---|
| `NOFOOD` | on unless the admin turns food on | No eating, no starvation |
| `BLITZ` | off unless the admin turns it on | Unlimited BTUs |
| `MARKET` | off | `buy`, `sell` and `market` refuse |
| `NO_PLAGUE` | on | No plague |
| `ALL_BLEED` | on | Tech and research gains leak from every country, not just allies |
| `MOB_ACCESS` | off | Mobility arrives only at the update |
| `RES_POP`, `TECH_POP` | off | Research doesn't limit population; tech cost doesn't grow with population |

Each update is 60 ETUs by default, and the admin sets how many real minutes
apart updates run (10 by default).

## Starter command set

Everything above, as commands, plus the handful of others a first session
actually reaches for:

| Command | Does |
|---|---|
| `break` | Leave sanctuary. One-way. |
| `census` | List your sectors and their contents. |
| `map` | Draw the sectors around a location. |
| `sect` | Full detail on one sector. |
| `explore` | Move civilians or military into nearby unowned land to claim it. |
| `designate` | Set a sector's designation. |
| `build` | Construct a ship, plane, land unit, or nuke. |
| `work` | Spend an engineer land unit's mobility to raise a sector's efficiency faster than the update would. |
| `show` | Look up reference tables — sector build costs, item stats, ship/plane/land-unit stats, product formulas. Doesn't touch your own data; it's the in-game manual. |
| `nation` | Your country's summary: tech, research, education, happiness, treasury. |
| `version` | Server version and a few global constants (like the tech factor). |

`show` is worth learning early and often — `show sect build`, `show ship
stats`, `show item`, and so on print exact numeric tables for anything you're
about to build or produce, straight from the server rather than from memory.

## Communication and diplomacy

Empire is multiplayer, and most of what happens to you happens because of
another country's decisions. The basic toolkit:

| Command | Does |
|---|---|
| `telegram` | Private mail to one or more named countries. |
| `announce` | Public mail to everyone. |
| `read` / `wire` | Read your telegrams / the announcements. |
| `reject` | Block telegrams or announcements from a given country. |
| `flash` | Real-time chat to one country — only if it has declared you Friendly or Allied. |
| `wall` | Real-time broadcast to every country that has declared you Allied. |
| `declare` | Set your relations toward another country. |
| `report` | Every country's status and a rough range for its tech, research, education and happiness. |
| `news` / `headlines` | The game's public event log. |
| `power` | Relative strength rankings across all countries. |

**Relations** run Allied > Friendly > Neutral > Hostile > At War, and they're
one-directional — what you declare about another country isn't what they've
declared about you, and each rule depends on one side's declaration. Declaring
a country Friendly lets its ships use your harbors and lets it `flash` you;
Allied adds your combat support and lets its `wall` reach you; Hostile makes
your interceptors and forts engage it; War sets your interdiction and support
missions against it. Full mechanical
effects of each level are in `references/diplomacy-and-communication.md`.

## Where this skill stops, and where to go next

This skill gets you to a working economy and a country that can talk to its
neighbors. Two things are deliberately shallow:

- **Military.** `references/military.md` explains what each class of ship,
  plane, land unit, and nuke is *for* — "here's what planes are good for,"
  not "here's how to win an air war." Combat resolution, fortification
  timing, and actual tactics are out of scope.
- **The economy in depth** — full production formulas, the distribution
  network (`distribute`/`threshold`/`deliver`), taxes, the market — is in
  `references/economy.md`.

| Question | Read |
|---|---|
| Sector types, designations, resources, production, distribution, taxes, market, infrastructure | `references/economy.md` |
| BTU/ETL exact numbers, tech/research/education/happiness formulas, food/starvation rates, plague | `references/nation-levels.md` |
| What each ship/plane/land-unit/nuke class is good for, missions, fortify/supply/mine/reserve basics | `references/military.md` |
| Telegram/announce/wall/flash/reject, relations/declare, news/report/power, realms and territory | `references/diplomacy-and-communication.md` |
| Rectangle/radius/wildcard sector targeting, worked examples | `references/syntax-basics.md` |
| Realm shorthand, unit-number lists, fleet/army/wing group letters, selectors | `references/syntax-advanced.md` |
| Command permission bits, the wire protocol, the gateway, server-side BTU/ETL mechanics, programmer glossary | `empire-server` skill |

The game's own manual (`info <topic>`) is the exhaustive original
documentation on anything this skill compresses — longer than a first read
needs. In this deployment the gateway doesn't pass `info` to the server: typing
it at the game prompt shows the topic in the play screen's help pane, and the
whole manual is on the site at `/manual`. The troff sources are in the server
repository's `info/` directory (below).

## Checking a fact against the server's source

The game server is open source. A copy is at
<https://github.com/jamiemccarthy/empserver-docker>
(`git clone https://github.com/jamiemccarthy/empserver-docker.git`); clone it
somewhere outside this project if you don't already have it. When a question is
about exactly what happens — a number, an order of events, why a command
refused or silently did nothing — and this skill or the `info` pages are
vague, read the code. The `info` pages are mostly right but leave out
conditions the code enforces: only the code says that a sector with `work`
under 100 will not export civilians.

Paths below are under `src/lib/` in that repository, except `info/`.

| Question | Look at |
|---|---|
| What an update does, and in what order | `update/main.c` (`update_main` calls every step in order), then the step itself: `prepare.c` (taxes, eating), `human.c` (food, starvation, growth, work), `populace.c` (loyalty, revolt), `sect.c` (efficiency, enlistment centers), `produce.c` (production), `deliver.c`, `distribute.c`, `nat.c` (the four levels), `age.c` (decay, leak, reserve), `mobility.c`, `plague.c`. `../server/update.c` only schedules updates |
| Why a command refused, what it costs, what it prompts for | `commands/*.c`, named by the command's first four letters or so: `thre.c` (`threshold`), `dist.c` (`distribute`), `enli.c` (`enlist`) |
| Product inputs, per-unit money cost, which resource is depleted | `global/product.config` (the table `show product` prints; for example the `tech` row is 1 gold dust, 5 oil, 10 lcm, $300, and `medical`, the research product, is the same inputs at $90) |
| Sector build cost, mobility cost, what each designation makes | `global/sect.config` |
| Ship, plane, land-unit and nuke stats | `global/ship.config`, `plane.config`, `land.config`, `nuke.config` |
| Server options (`BLITZ`, `ALL_BLEED`, `RES_POP`) and numeric constants | `common/conftab.c`, `global/constants.c`, `global/options.c` |
| Military control, BTU and happiness helpers | `subs/control.c` (military control), `common/btu.c`, `common/hap_fact.c` |
| The manual text itself | `info/*.t` (troff source; `Products.t`, `Sector-types.t`, `Technology.t` are the economy ones) |

Habits that make this quick:

- `grep -n` for the item or constant name (`I_CIVIL`, `SCT_ENLIST`,
  `sct_dist`) and read only the function around the hit.
- A condition written `if (...) continue;` or `return` inside a loop is a
  silent skip; list them, because each one is a way a command "worked" but did
  nothing.
- The code shows what the server does, not what a particular game has
  switched on. Options and constants can differ per game: confirm with
  `version` and `show` in the game before telling a player a number.
- Say in the answer that you checked the source, and which file, so the
  next reader knows how far to trust it. If the code and this skill disagree,
  fix the skill.
