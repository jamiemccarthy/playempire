# Advanced targeting: realms, unit lists, groups, and selectors

Beyond the four basic forms in `references/syntax-basics.md`, Empire's
command parser supports naming a saved area, listing specific unit numbers,
grouping units under a letter, and filtering any of the above with a
condition. These are worth knowing but aren't needed for a first session.

## Named realms: `#n`

A **realm** is a rectangle of coordinates saved under a country-specific
name, set up with the `realm` command (see
`references/diplomacy-and-communication.md`). Once saved, `#1` stands in for
that rectangle anywhere a command would take one; `#` alone abbreviates
`#0`, the first realm. `map #` draws whatever rectangle realm 0 is currently
set to — it only works once that realm has actually been defined.

## Unit-number lists: `n1/n2/n3`

Slash-separated ship, plane, or land-unit numbers target exactly those
units, e.g. `3/7/12`. A lone `/` in a unit-list slot means *no units* —
useful when a command takes more than one unit-list argument and you want to
leave one of them empty rather than omit it and shift the remaining
arguments.

## Group letters: `army`, `wing`, `fleet`

`army`, `wing`, and `fleet` assign a single letter to a set of land units,
planes, or ships respectively, so the whole set can be referred to by that
letter instead of listing every number. `fleet a 4/7/12` puts ships 4, 7,
and 12 under fleet letter `a`; afterward, `ship a` means all three. More
than one unit can share a letter, and `~` is the default letter for anything
not explicitly assigned.

## Selectors: `?cond&cond&...`

A selector appended to a range or wildcard target filters it down to items
matching every condition, each written `<field><op><value>` with no spaces:

| Operator | Means |
|---|---|
| `=` | equal |
| `#` | not equal |
| `<` | less than |
| `>` | greater than |

Multiple conditions combine with `&` (AND). The field names are the same
ones `census`/`show` print for that item type — `des` (designation), `mil`,
`civ`, `gun`, `mob`, and so on; the exhaustive field list per command is
`info Selector` in-game.

Examples:

- `census * ?oldown=own` — sectors you're the historical owner of.
- `ship * ?food=0` — ships carrying no food.
- `sect # ?mil>5` — sectors in realm 0 with more than 5 military.
- `cen * ?des=h&lcm<100` — harbors with under 100 light construction
  material.
- `census -4:4,-2:2 ?des=m&shell=0&civ<mil` — mines near your capital with no
  shells and fewer civilians than military.
- `ship ~ ?des=d&mil>5` — destroyers with more than 5 military, not
  currently in any fleet (the `~` targets ships still on the default
  letter).
