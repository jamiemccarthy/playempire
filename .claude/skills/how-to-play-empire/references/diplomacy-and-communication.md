# Diplomacy and communication

Relations, the message commands, and the reporting commands that tell you
what's happening in the world. This is the depth layer behind SKILL.md's
"Communication and diplomacy" section.

## Relations

Five levels, in a fixed order that comparisons rely on:

**Allied > Friendly > Neutral > Hostile > At War**

Set with `declare` (`declare <alliance|friendly|neutrality|hostile|war>
<country|*>`); `relations` shows both directions for each country.
Relations are **one-directional** — what you declare toward another country
is independent of what they've declared toward you, so you can be Friendly
toward a country that has declared War on you. Where a rule below depends on
a relation, it says whose declaration counts.

What each level means, mechanically:

- **Allied** — your forts, ships, planes, and artillery support a country
  you've declared Allied in battle; it can fly over your territory without
  triggering a warning (and without you being told); your `wall` reaches
  every country that has declared *you* Allied;
  with the `ALL_BLEED` option off, you share in the technology and research
  of countries you and they have both declared Allied. `ALL_BLEED` is on by
  default, and in this deployment, which shares everyone's gains with
  everyone regardless of relations (`nation-levels.md` § Technology). Allied
  implies Friendly trade relations too.
- **Friendly** — a friendly country's ships may enter your harbors, load and
  unload goods, and get repaired there; you may `tend` their ships and `spy`
  on them without consequence; they may `flash` you. You're still warned
  when they overfly you, and enough overflights downgrade your relation
  automatically.
- **Neutral** — the starting relation toward every country. Overflight
  triggers a warning and an automatic downgrade; a caught spy is deported.
- **Hostile** — your interceptors attack that country's planes over your
  territory, your forts fire on its ships in range, and your anti-satellite
  weapons, ABMs and anti-missile ships go after its satellites and missiles;
  a caught spy is shot.
- **At War** — the state you declare when committing real resources against
  a country; your units on interdiction and support missions act against
  it.

Some downgrades happen on their own: if a country you're Allied with attacks
you, or a country you're Neutral toward overflies or attacks you, your
relation toward it drops to Hostile. Nothing automatic ever reaches At War.

Telegrams and announcements aren't gated by relations at all — `reject` is
the tool for blocking those, independent of the relations ladder.

## Telegram, announce, and mail

- **`telegram`** — private mail to one or more named countries. Persists in
  the recipient's mailbox until read. The update's production report and
  other game notices arrive the same way.
- **`announce`** — public mail to everyone; old announcements expire.
- **`read`** — reads your telegrams. **`wire`** reads announcements (`wire
  3` re-reads the last three days).
- **`reject <reject|accept> <mail|announcements|loans> <COUNTRY>`** — stops
  or restarts telegrams, announcements, or loan offers from a country,
  independent of your declared relations toward it. `accept` with no change
  shows a country's current settings.

## Flash and wall (real-time chat)

- **`flash <COUNTRY> [message]`** — a real-time message to one country that
  is logged in. It goes through only if *that country* has declared you
  Friendly or Allied (a deity can always be flashed, and can flash anyone).
- **`wall [message]`** — a real-time broadcast to every logged-in country
  that has declared *you* Allied.

Both skip a recipient who has turned flash messages off (`toggle flash`).

`telegram`, `announce`, `read`, `wire`, `flash` and `wall` cost 0 BTU and no
mobility, so two players can converse (or trade threats) as fast as they can
both type, regardless of what state their economies or militaries are in.
Not everything on this page is free: `declare` and `reject` cost 2 BTUs,
`origin` 1, and renaming your country with `change country` costs 254 BTUs
and a tenth of your money unless the game is `BLITZ`. `list` shows every
command's cost.

## Reporting and intelligence

- **`report <COUNTRIES>`** — each country's status (active, in sanctuary,
  in flux…) and a rough range for its tech, research, education and
  happiness, worked out relative to your own levels.
- **`news`** / **`headlines`** — the game's public event log: battles,
  territory changes, and other notable happenings visible to everyone.
- **`power`** — relative strength rankings across all countries, a coarse
  measure of who's strong without revealing their internals.
- **`nation`** — your own country's summary (see `references/nation-levels.md`
  for what the four levels shown there mean).

## Realms and territory

- **`realm`** — saves a numbered rectangle of coordinates so a frequently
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

- **`change country`** / **`change representative`** — in Empire, these
  rename your country or change its *representative*, the password it logs
  in with. This deployment's gateway logs in for the player with both, so it
  refuses `change` with a message saying the web client manages them (see
  the `empire-server` skill).
- **`name`** — an entirely different command: it names a **ship** (`name
  <SHIPS> <NAME>`), not the player or the country. `name <SHIPS> ~` clears
  the names of those ships.
