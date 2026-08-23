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
