# Nation levels, BTUs, ETL, and population

The country-wide numbers that change slowly, update by update, and the
budgets that limit a session. This is the depth layer behind SKILL.md's
"Mobility, BTUs, and ETL" and "Food and survival" sections.

## BTUs (Bureaucratic Time Units)

The currency most commands cost. Generated from the civilian population of
your **capital** specifically — no capital, no BTU income at all — and capped
at a maximum (640 by default). Deities and visitors are exempted from the
cost entirely.

This deployment's gateway keeps a session logged in indefinitely rather than
reconnecting per command, which changes exactly when BTUs get granted. That
nuance — and the exact code path — lives in the `empire-server` skill's
glossary under **BTU**; load that skill if the gateway's behavior itself is
in question. For playing the game, the practical takeaway is: BTUs regenerate
over time up to the cap, most things you type cost some, and running out
means waiting rather than being blocked forever.

## ETL (Elapsed Time Limit)

A daily cap on minutes logged in, shown as the first number in the game's
command prompt, resetting at midnight server time. The default limit is a
full day, so it's rarely a real constraint. As with BTUs, how a permanently
open gateway session accrues this is a gateway-specific nuance documented in
the `empire-server` skill's glossary under **ETL** — load that skill for the
mechanics of parked sessions specifically.

## ETU (Empire Time Unit) and the game clock

The game's internal clock tick. A fixed number of ETUs always separates
updates — if updates are scheduled closer together or farther apart, the ETU
itself stretches or shrinks to compensate, so formulas priced "per ETU"
(growth, production, eating) stay consistent regardless of the real-world
update schedule.

## The update

The periodic tick where the world advances: production happens, goods move,
population eats and grows, and the four national levels below recalculate.
The order is fixed and matters, because later steps see the results of
earlier ones:

1. Prepare
2. Produce
3. Deliveries
4. Export distribution
5. Import distribution
6. Level changes (tech/research/education/happiness)
7. Decay
8. Mobility regeneration

## The four national levels

Technology, research, education, and happiness (`nation` shows all four).
Each recalculates every update by the same general pattern: a breakthrough
chance, a logarithmic growth delta scaled by a production-efficiency
multiplier, a bleed toward a target driven by current spending, and passive
decay.

- **Technology** gates what you're allowed to build and scales your combat
  and production tech factor (shown by `version` and `nation`).
- **Research** feeds technology.
- **Education** feeds both research and technology, and its p.e. multiplier
  is the clearest example of the shared formula:  civilians-per-graduate
  divided by total civilian population — so a larger country turns the same
  raw output of "graduates" into a smaller percentage-point rise. The same
  p.e. shape applies to the other three levels, with different constants.
- **Happiness** uses education's formula shape with its own constants, and
  keeps civilians from getting unhappy enough to revolt. Low happiness has
  real consequences for civilian behavior; this skill doesn't go further
  into exactly what.

## Food and population

Civilians and military in a sector each eat 0.0005 units of food per ETU
(1,000 people eat 24 units over a 48-ETU update) — uncompensated workers
don't consume food. Farm-productive sectors grow food, scaled by fertility
and sector efficiency. A sector self-sufficient in food doesn't need
deliveries; one that isn't depends on the distribution network
(`references/economy.md`) to keep it fed.

**Starvation** hits any sector that can't cover its civilians' and
military's food needs at update time: the update figures out what fraction
can be fed and kills the rest, up to a maximum of half the sector's civilian
and military population. There's no partial warning beyond watching the
stock number — by the update that shows zero, the loss has already
happened. The `starvation` command lists every sector headed for this
outcome, so it's worth checking proactively rather than after the fact.

## Plague

A chance, each update, of disease killing population — more likely at high
population and low research, and switched off entirely if the server has the
`NO_PLAGUE` option set. Not something a player controls directly beyond
keeping research up and population density reasonable.
