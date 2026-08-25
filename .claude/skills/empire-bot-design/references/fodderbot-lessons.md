# Fodderbot: what a 1999 attempt at this problem looked like

Full source is in `fodderbot_1_0/` downloadable as a zip from
<https://web.archive.org/web/20070000000000*/https://telepath.com/~dennison/Ted/Fodderbot/Fodderbot.html>
(12 CLIPS files, plus a Windows client/engine as 32-bit DLLs and executables
— those don't run on this stack and aren't the point; the rule logic in the
`.clp` files is). The project page is archived at `fodderbot-page.txt` in
the repo root. Everything below comes from reading both directly, not from
secondhand summary.

## Architecture

Four parts, glued together by an Ada controller that isn't in this checkout:

- **The Empire client** — the text-based Wolfpack client, hacked to expose
  its I/O as callable functions (`SCI_Move`, `SCI_Census`, `SCI_Designate`,
  and so on) instead of a console, compiled to a DLL.
- **CLIPS** — a forward-chaining rule engine: `deftemplate` defines fact
  shapes, `defrule` matches patterns against the fact base and fires actions,
  `defmodule` namespaces rules with explicit import/export, and an explicit
  `focus` stack controls which module's rules are even eligible to fire.
- **The rule files** (`.clp`) — the actual decision logic, described below.
- **The controller** (Ada, not in this checkout) — parses client output into
  CLIPS facts (`(mapped x y des)`, `(censused ...)`, `(moved ...)`) and calls
  back into the client when a rule fires an action.

The dispatcher (`Dispatcher.clp`) runs the whole thing as a strict linear
pipeline using a `(state ...)` fact and `focus`, not a real scheduler:
`initial-explore` → `initial-designation` → `initial-population` →
`set-distribution` → `done`. There's no going back to an earlier phase and no
interleaving — once population is being allocated, exploration rules can't
fire even if more territory becomes available.

## What it actually does, phase by phase

- **`Init-Explore`** — breaks sanctuary, then expands outward in rings by hex
  distance from two seed sectors (0,0 and the second starting sector, 2,0),
  alternating which seed is the source and increasing the search radius each
  time a ring is exhausted. `Path.clp` implements a real (if simple/greedy)
  pathfinder: it marks sectors reachable from the source as "connected," then
  grows minimum-weight paths through them, weighting a sector to move into by
  its designation — highway 0, wilderness 5, mountain 10, sea 10000
  (effectively impassable), anything else 3. Every claimed wilderness sector
  gets redesignated a highway (`+`) immediately.
- **`Init-Des`** — turns raw territory into an economy using fixed ratios:
  20% of sectors become mines (picking the highest-mineral candidate first),
  10% gold mines, 20% agribusiness. Warehouses go up centrally first, then
  fill any gap where a sector is more than 10 away from one, with a fallback
  rule that forces coverage of an outlier even if nothing else qualifies.
  Industry (banks, light and heavy manufacturing) is built at roughly one
  plant per four resource-producing sectors of the matching kind.
- **`Init-Pop`** — redistributes the starting population off the two seed
  sectors, in a fixed priority order (agribusiness, then warehouses, then
  mines/industry, then plain roads), capping how many civilians go into each
  sector type, and proactively shipping food to the second seed sector so it
  doesn't starve while waiting for its own production to come online.
- **`Set-Distributions`** — routes every non-warehouse sector's surplus to
  its nearest warehouse by hex distance, and sets `threshold` values per
  commodity by designation (iron threshold 1 at a mine, 100 at industry that
  consumes it; gold dust 1 at a mine, 100 at a bank; similarly for LCM/HCM at
  manufacturing sectors).

That's the entire system. It stops there — no military, no diplomacy, no
reaction to being attacked, no reading a telegram, nothing after the initial
build-out completes. The project page confirms this was known and
intentional: of its own four stated goals (explore/expand, manage
production, route goods, set up defenses), only the first three shipped.

## What's worth taking, and what isn't

**Worth taking, as reference numbers to re-derive rather than trust
verbatim:** the designation ratios (roughly a fifth of territory to mines,
a fifth to agriculture, a tenth to gold), the warehouse coverage radius
concept, and the priority order for filling new sectors with population.
These read as genuinely reasonable early-game defaults, not arbitrary
choices — but they were tuned against whatever Empire build Fodderbot
targeted around 1999, and this deployment runs Wolfpack 4.4.1. Confirm
against `show sect stats`/`show product` (see `how-to-play-empire`'s
`references/economy.md`) before trusting a specific number, the same way
Fodderbot's own author admitted he should have pulled them from `version`
instead of hardcoding them as CLIPS facts (`(max-gather 7.2)`,
`(gather-per-civ 0.078)`, `(civ-eat-rate 0.03)`, and others, in
`Init-Pop.clp`).

**Worth taking as an architectural pattern:** the split between mechanical
subroutines (`Path.clp`'s pathfinding, the ratio-based designation rules) and
the sequencing logic that decides what phase to be in. That split maps
cleanly onto "let code do the arithmetic, let the model make the judgment
calls" — Fodderbot just had no judgment-making component at all, because
CLIPS facts and rules aren't suited to open-ended reasoning about what an
opponent's telegram means.

**Not worth taking:** the linear-pipeline dispatcher. It works for a
one-shot startup sequence but has no way to react to anything — an attack,
an opportunity, a telegram — once past its current phase. A bot meant to
play an ongoing game, not just bootstrap one, needs a loop that can react,
not a pipeline that runs once and stops.

**Licensing note:** the `.clp` files are GPLv2 (per their header comments).
That matters only if actual source gets reused or adapted line-for-line;
reusing the ideas and ratios described above, as this document does, isn't a
licensing question.
