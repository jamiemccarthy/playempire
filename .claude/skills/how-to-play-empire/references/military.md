# Military

What each class of unit is *for*, plus the mechanics around keeping them
functional — missions, fortification, supply, mine-laying, morale. This is
deliberately shallow: it stops at "here's what a plane is good for," not "how
to win an air war." Combat resolution and actual tactics are out of scope for
this skill.

## Land units

Roughly, from lightest to heaviest:

- **Infantry** — cheap, general-purpose ground troops. The default unit for
  holding territory.
- **Cavalry** — faster than infantry, at the cost of some staying power.
- **Supply** — carries commodities to keep other units fed and armed in the
  field rather than fighting itself.
- **Armor** (light through heavy tiers) — the main offensive punch, higher
  cost and higher combat strength.
- **Artillery** (light through heavy tiers) — ranged bombardment rather than
  direct engagement.
- **Engineers** — build and repair infrastructure and fortifications rather
  than fight.
- **Mechanized infantry** — infantry with vehicle mobility, a middle ground
  between infantry and armor.
- **Marines** — land units built to come ashore from ships, for taking
  territory ships alone can't reach.
- **Security** — garrison/police-type units, oriented toward holding and
  suppressing rather than attacking.
- **Radar** — detection rather than combat.
- **AA (anti-aircraft)** — defense against air attack specifically.

`show land stats` prints exact attack/defense/speed/cost numbers per type;
`show land capabilities` shows what each type can and can't do (carry cargo,
build things, etc.).

### Reserves

The reserve is one country-wide number of people (`nation` and `budget`
show it), not men standing in a sector. Two commands move people in and out
of it:

- `demobilize <SECTS> <NUMBER>` turns military back into civilians in the
  sectors you name. It asks "New civilians on active reserve? (y/n)"; answer
  `y` and the same number is added to the reserve. It costs $5 per man, and
  skips sectors under 60% efficiency or that you conquered rather than
  founded.
- `enlist <SECTS> <NUMBER>` turns civilians into military, drawing the men
  from the reserve. With an empty reserve it prints "No military reserves
  left" and does nothing. It works in any sector you originally owned that
  has civilians, not only enlistment centers. At most half a sector's
  civilians can be drafted per command, 500 per sector, and a sector holds
  at most 999 military. Sectors whose civilians are unhappy (loyalty above
  70) refuse. A negative number sets a quota: `enlist * -100` brings each
  sector up to 100 military.

The only way to put people into the reserve is `demobilize` with `y`. A new
country starts with an empty reserve, so `enlist` does nothing until you
have demobilized some military into it. Demobilizing a sector's military
just to enlist them elsewhere moves men between sectors for $5 each; if what
you want is more military overall, use enlistment centers instead.

Reservists are paid 1/10 of what active military are, so holding men in the
reserve is cheap. The reserve shrinks about 1% per 24 ETUs.

**Enlistment centers** (`e` designation) work separately from the reserve.
At each update, a center at 60% efficiency or better converts civilians to
military at $3 each, without touching the reserve. It needs military already
in the sector to do this quickly: it stops once military reach half the
civilians, and with no military present it enlists only a trickle.
Each update it converts up to `etus * (10 + military) * 0.05` civilians, so
every military man already there speeds it up. To bring more civilians to
convert, use `distribute` plus `threshold c` (`economy.md` § Distribution
network).

## Ships

Empire's ship classes map to real historical categories, and the naming is
mostly self-explanatory once you know the categories exist: destroyers and
frigates (fast, general-purpose, moderate combat), cruisers and battleships
(heavier combat, slower), carriers (carry and launch planes), submarines
(stealthier, often anti-shipping), transports/cargo ships (carry land units
and commodities), and minesweepers/minelayers (the sea-mine equivalent of
`lmine`, below). `show ship stats` and `show ship capabilities` give the
exact numbers and what each class can carry or do — cargo capacity varies
enormously between a destroyer and a transport, for instance.

## Planes

Grouped by role rather than by era:

- **Fighters** — air-to-air, contest control of the sky.
- **Bombers** — strike ground targets and sectors.
- **Attack planes** — strike ships and land units, distinct from bombers'
  sector targeting.
- **Reconnaissance / spy planes** — intelligence-gathering, no combat role.
- **Transports** — carry cargo or paratroopers by air.
- **ASW (anti-submarine warfare)** — hunt submarines specifically.
- **Interceptors** — a defensive fighter role, tuned to respond to incoming
  raids.

`show plane stats` and `show plane capabilities` give exact numbers and
range/cargo figures.

## Nukes

Two families — fission and fusion — differing mainly in yield and the
infrastructure needed to build them. `show nuke stats` gives exact figures.
Using one leaves lingering fallout in the target area (see **fallout** in the
`empire-server` skill's glossary), which affects habitability for a period
afterward.

## Missions

Units (mostly ships and planes) can be assigned a standing mission rather
than a one-off order, so they act automatically when a relevant situation
arises:

- **Interdiction** — attack enemy units passing through an area.
- **Support** — assist a friendly unit's combat.
- **Escort** — protect a specific friendly unit or convoy.
- **Air defense** — respond to incoming air attacks.
- **Reserve** — held back, available to respond rather than acting
  proactively.

### Without a mission assigned

A unit with no mission set isn't defenseless — it still reacts on its own:

- **Land units** react to an attack by superior force on any sector within
  their reaction radius (see `range`/`lrange` below), moving to help.
- **Ships** return fire against artillery, naval gunfire, and boarding
  attempts within range. Forts always return fire, regardless of range
  settings.
- **Fighters** fly interception missions automatically against hostile
  planes over your own territory. The **air patrol** mission does something
  similar but narrower: it only triggers against nations you're At War with,
  and in exchange lets your planes overfly territory they don't own to reach
  the fight.

### Reaction range: `range`, `lrange`

`range` sets how far a plane will travel to react to a threat or carry out a
mission — its reaction radius; `lrange` is the land-unit equivalent. A
mission can't be assigned a distance beyond this cap, which makes both
commands useful for restricting an expensive point-defense unit (an
interceptor, ABM, or SAM) to covering just a small area instead of roaming.

Missiles are the one gotcha: they make no return trip, so they reach
**double** their set range. A missile meant to reach 6 sectors out needs
`range <missile> 3`, not 6.

## Attacking spends mobility, not BTUs

`attack`, `assault`, and similar commands draw from the same per-unit
mobility budget as movement (see SKILL.md's "Mobility, BTUs, and ETL") — not
from your country's BTUs. A unit that's spent its mobility can't attack again
until the next update replenishes it, even in a `BLITZ` game where BTUs are
never the constraint. In practice this means combat between two players can
run in real time, but only up to however much mobility is currently banked on
each side.

## Fortify, supply, and mines

- **`fortify`** — a land unit digs in, generally trading mobility for
  improved defense in place.
- **`supply`** — draws or distributes commodities (shells, guns, petrol) to
  keep units in the field combat-ready, spending mobility to do so.
- **`lmine`** — lays or clears land mines in a sector, a defensive area-denial
  tool independent of the sea minelayer ships mentioned above.

## Morale

Units have a morale value that affects their combat effectiveness, generally
built up by experience and eroded by losses or neglect. This skill doesn't go
further into the exact formula — see `info Morale` in-game if the precise
mechanics matter to a decision.
