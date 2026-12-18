---
name: empire-bot-design
description: >
  Design considerations for a future LLM-driven bot (Claude Haiku, GPT, or similar)
  that plays Empire as a country against human players, through this project's
  existing gateway. No bot exists yet — this is a design-knowledge skill, not an
  implementation guide, and should be loaded any time the conversation is about
  designing, scoping, or architecting an AI opponent for Empire, comparing
  approaches, or estimating what such a bot would cost to run — even before any
  code gets written. Covers what Fodderbot (a 1999 CLIPS expert-system predecessor)
  got right and wrong, how a bot plugs into the existing gateway/session
  architecture as just another logged-in country, state representation and context
  budgeting for a persistent real-time game, decision cadence and model tiering to
  control cost, tool-use design for issuing Empire commands, and safety/fairness
  guardrails against catastrophic mistakes or a bot reading game state a human
  player couldn't see. For game mechanics and vocabulary, load `how-to-play-empire`.
  For the wire protocol, the gateway's session model, and BTU/ETL internals, load
  `empire-server`. For how this Rails app actually calls an LLM — Cloudflare AI
  Gateway, client gem choice, rate-limit handling in jobs — load `ai-features`.
---

# Designing an Empire-playing bot

No bot has been built yet. This skill exists to answer design questions before
code gets written, so early choices (how the bot sees the world, how often it
decides anything, what it's allowed to touch) don't get made by accident inside
whatever gets prototyped first. It's a companion to three skills that already
exist: `how-to-play-empire` for what the game means, `empire-server` for how the
gateway and wire protocol work, and `ai-features` for how this app calls a model
at all. This skill is where those three meet a fourth problem — an autonomous
decision loop — that none of them cover on their own.

## Why this isn't a typical agent task

Empire is real-time and persistent rather than turn-based: the world advances on
its own clock whether or not anyone is deciding anything, and a country that
does nothing doesn't pause the game — it just falls behind. That rules out the
usual agent pattern of "call the model, wait for its answer, act on it,
repeat" as the *whole* design, because the world doesn't wait either.

It also helps that Empire already rations action for human players — BTUs and
ETL (see `empire-server`'s glossary) cap how much any one country can do per
session. A bot session is throttled by the exact same mechanism a human's is,
which is a gift: it puts a hard ceiling on how much damage a bad decision loop
can do per unit time, and it means "how often should the bot act" has a
game-imposed answer to design around rather than an arbitrary one.

The country's state is large — hundreds of sectors and units — but any single
decision only needs a slice of it. And the decisions themselves split into two
different kinds that call for different tools entirely:

- **Mechanical decisions** — where to route goods, what path a unit should
  walk, how much to designate of what, what threshold to set. These are
  arithmetic and graph search. An LLM is a slow, expensive, occasionally wrong
  way to compute them.
- **Judgment calls** — whether to trust a telegram, when a build-up looks like
  a real threat, what to say to a country that just declared war. These have
  no formula. This is where a language model actually earns its cost.

Keeping that split explicit in the architecture — rather than asking one model
call to do both — is the single biggest design lever available, and it's the
lesson Fodderbot's own limitations point at.

## What Fodderbot teaches us

Fodderbot (1999, University of Tulsa, CLIPS expert system + a hacked Wolfpack
client + an Ada controller) is a full prior attempt at this exact problem.
See <https://web.archive.org/web/20070000000000*/https://telepath.com/~dennison/Ted/Fodderbot/Fodderbot.html>.
The detailed writeup is in `references/fodderbot-lessons.md`; the three points
worth carrying forward without reading further are:

1. **It never touched diplomacy, communication, or war judgment at all** —
   not because those didn't matter, but because a rule-based system had no
   way to do them. That gap is exactly what a language model closes. Don't
   spend a first version's effort re-solving the mechanical problems Fodderbot
   already solved reasonably well (exploration, initial designation ratios,
   distribution routing); spend it on the things Fodderbot's architecture made
   impossible.
2. **It hardcoded game constants as facts** (`civ-eat-rate 0.03`,
   `max-gather 7.2`, and others) with its own source comment admitting they
   should have come from the server's `version` command instead. Those
   numbers came from whatever late-90s server build it targeted and aren't
   guaranteed to match this deployment's Wolfpack 4.4.1. Any bot design should
   read live values (`show`, `version`) rather than baking in numbers,
   whether in code or in a prompt.
3. **It only ever delivered three of its own four stated goals** — explore,
   designate, distribute — and never got to "set up decent defenses." Scoping
   a first version honestly, the same way, is a feature, not a shortcut.

## The bot is just another gateway session

Per `empire-server`: the gateway holds one long-lived logged-in session per
playing country, and turns server output into JSON it posts back to Rails.
That's the integration point. A bot doesn't need a different door into the
system — it needs a decision loop that produces the same commands a human
would type, fed through the same session, reading the same JSON a browser
session already consumes.

That framing has two consequences worth designing around from the start,
covered in full in `references/safety-and-fairness.md`:

- **The bot should not see anything a human player logged into that country
  couldn't see.** No reading another country's data straight out of Postgres,
  no bypassing BTU/ETL. If bots and humans are ever going to play in the same
  world, "the bot cheats a little for convenience" is exactly the shortcut
  that stops being harmless the day a human is on the other side of it.
- **The bot's "eyes" are parsed command output, not raw game state.** The same
  `census`, `map`, and selector-filtered queries (the `how-to-play-empire`
  skill's `references/syntax-advanced.md`) that a human or a script would use are what feeds
  the bot's model of the world.

## State representation and context budgeting

Dumping a full `census`/`map` into the model on every decision is expensive
and mostly wasted — most of a large country's detail is irrelevant to any one
decision. Two things make this tractable:

- **Selectors do the filtering before the model ever sees anything.**
  `census * ?food<10` or `starvation` (see `how-to-play-empire`) already
  narrow "the whole country" down to "the sectors that need a decision," the
  same way a human player would query rather than reading every sector by
  hand.
- **Keep a running, compact summary that updates incrementally** — treasury
  trend, threat list, production totals — rather than reconstructing the
  world from scratch each time the model is asked to decide something. Let
  the model call a tool to drill into one sector or unit's full detail only
  when a specific decision needs it, the same way this project's own `info`
  pages are longer than a first read needs and nobody reads them end to end
  every time.

## Decision cadence and cost

The world ticks every ten minutes in a blitz game, and game commands take
effect within seconds; nobody should be calling a model every few seconds.
A human player doesn't decide something every few seconds either — they
log in, look around, issue a batch of commands, and leave. Model a bot's
decision loop the same way: run it once per game update, or on a fixed
interval that's cheap to tune, not once per line of server output.

Within that loop, not every decision deserves the same model. Routine upkeep
— checking `starvation`, topping off a threshold, continuing an exploration
pattern — is cheap and frequent, and a fast/cheap model (or, per the
mechanical/judgment split above, no model at all) is the right tool. Genuinely
judgment-heavy moments — drafting a telegram, evaluating whether a build-up is
a real threat, deciding on a declaration of war — are rare and worth a
stronger model's cost. `references/agent-architecture.md` goes into this
tiering, plus the harder question of how the bot should learn about events
that happen between decision cycles (an attack doesn't wait for the next
scheduled check-in). For the mechanics of actually calling a model from this
app — the Cloudflare AI Gateway path, which client gem, rate-limit handling
in a background job — load `ai-features`; that skill doesn't know anything
about Empire and doesn't need to.

## Tool-use, not free text

Give the model a constrained set of tools mapped onto real Empire commands,
rather than letting it free-type wire-protocol lines it might get subtly
wrong — command abbreviation, `?selector` syntax, direction letters are all
places a plausible-looking string is actually invalid. For anything that's
pure computation — pathing between sectors, threshold math, the
percentage-based designation ratios Fodderbot's `Init-Des` module used — do
the computation in code and hand the model the result to approve, or the
actual decision underneath it (build here at all? prioritize this over that?)
that a formula can't make for it.

## Where this skill stops, and where to go next

| Question | Read |
|---|---|
| Fodderbot's full architecture, what it did and didn't implement, its exact heuristics | `references/fodderbot-lessons.md` |
| State summarization, decision cadence, model tiering, handling events between cycles | `references/agent-architecture.md` |
| Fairness (no privileged reads, BTU/ETL parity), guardrails against irreversible mistakes, evaluating play quality, cost risk from a 24/7 world | `references/safety-and-fairness.md` |
| Game mechanics, commands, sectors, economy, military, diplomacy | `how-to-play-empire` |
| The gateway, wire protocol, session model, BTU/ETL internals | `empire-server` |
| Calling an LLM from this app at all — gateway routing, client gem, rate limits | `ai-features` |

Nothing here is a commitment to a particular framework, agent loop library, or
model. The goal is a set of constraints and questions any future
implementation has to answer, grounded in what this specific game and this
specific gateway actually require — not generic agent advice that would apply
equally to any other domain.
