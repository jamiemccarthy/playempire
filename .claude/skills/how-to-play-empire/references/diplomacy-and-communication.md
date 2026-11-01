# Diplomacy and communication

Relations, the message commands, and the reporting commands that tell you
what's happening in the world. This is the depth layer behind SKILL.md's
"Communication and diplomacy" section.

## Relations

Five levels, in a fixed order that comparisons rely on:

**Allied > Friendly > Neutral > Hostile > At War**

Set with `declare` (`declare <alliance|friendly|neutrality|hostile|war>
<country|*>`). Relations are **one-directional** — what you declare toward
another country is independent of what they've declared toward you, so you
can be Friendly toward a country that has declared War on you.

What each level means, mechanically:

- **Allied** — your forts, ships, planes, and artillery support an ally in
  battle; an ally can fly over your territory without triggering a warning
  (and without you being told); `wall` reaches all your Allied countries;
  with the `ALL_BLEED` option off, you share in the technology and research
  of countries you and they have both declared Allied. `ALL_BLEED` is on by
  default, and in this deployment, which shares everyone's gains with
  everyone regardless of relations (`nation-levels.md` § Technology). Allied
  implies Friendly trade relations too.
- **Friendly** — a friendly country's ships may enter your harbors, load and
  unload goods, and get repaired there; you may `tend` their ships and `spy`
  on them without consequence; `flash` requires at least Friendly (a deity
  can always be flashed regardless of relations). Repeated unwarned
  overflight still downgrades relations automatically.
- **Neutral** — the default toward every country. Overflight triggers a
  warning and an automatic downgrade; a caught spy is deported.
- **Hostile** — your intercepting units (planes, forts, ABMs, anti-satellite
  and anti-missile ships) will actively try to stop that country's
  overflights, incoming missiles, and satellites; a caught spy is shot.
- **At War** — the state you declare when committing real resources against
  a country; units already on a mission react to that country's movements.

Telegrams and announcements aren't gated by relations at all — `reject` is
the tool for blocking those, independent of the relations ladder.

## Telegram, announce, and mail

- **`telegram`** — private mail to one or more named countries. Persists in
  the recipient's mailbox until read.
- **`announce`** — the same mechanism, addressed to everyone.
- **`read`** (or `wire`) — reads your own mailbox.
- **`reject`** — blocks telegrams or announcements from a specific country,
  independent of your declared relations toward them.

## Flash and wall (real-time chat)

- **`flash`** — a real-time message to one country, requiring at least
  Friendly relations (or a deity recipient).
- **`wall`** — a real-time broadcast to every connected Allied country.

Both are skipped for any recipient who has turned their `flash` flag off,
regardless of relations.

`telegram`, `announce`, `read`, `wire`, `flash` and `wall` cost 0 BTU and no
mobility, so two players can converse (or trade threats) as fast as they can
both type, regardless of what state their economies or militaries are in.
Not everything on this page is free: `declare` and `reject` cost 2 BTUs,
`origin` 1, and renaming your country with `change country` costs 254 BTUs
and a tenth of your money unless the game is `BLITZ`. `list` shows every
command's cost.

## Reporting and intelligence

- **`report`** — your own accumulated intelligence about other countries,
  built from what you've observed rather than told outright.
- **`news`** / **`headlines`** — the game's public event log: battles,
  territory changes, and other notable happenings visible to everyone.
- **`power`** — relative strength rankings across all countries, a coarse
  measure of who's strong without revealing their internals.
- **`nation`** — your own country's summary (see `references/nation-levels.md`
  for what the four levels shown there mean).

## Realms and territory

- **`realm`** — saves a named rectangle of coordinates so a frequently
  referenced area can be typed as a short name (e.g. `#1`) instead of full
  coordinates every time. Per-country, managed entirely by the `realm`
  command.
- **`territory`** — sets a number from 1 to 99 on each sector you name, a
  label of your own choosing that shows in the `ter` column of `census`. It
  has no effect on the game; it's for picking sectors out later with a
  selector (`census * ?terr=27`). There are four separate label fields,
  `terr` and `terr1`–`terr3` (`territory <SECTS> <NUMBER> 1` sets `terr1`),
  so one sector can carry, say, an island number and a role number at once.

## Change and name (a common point of confusion)

- **`change country`** / **`change representative`** — renames your country
  or your in-game representative name. Since your country's name is also its
  login credential, this deployment's gateway intercepts the command; see the
  `empire-server` skill for why.
- **`name`** — an entirely different command: it renames a **ship**
  (`name <SHIPS> <NAME>`), not the player or the country. `name * ~` clears a
  fleet's names.
