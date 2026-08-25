# State, cadence, and model tiering

The depth layer behind SKILL.md's "State representation and context
budgeting" and "Decision cadence and cost" sections — the actual design
questions to answer, not answers, since no bot exists yet to have made these
choices.

## Summarizing state instead of replaying it

A country a real-time day old, in a blitz game, already has more sectors and units
than fit comfortably in a single decision's context, and that only grows. The
question isn't whether to summarize — it's where the summary lives and how
it stays current:

- **Maintain it outside the model, incrementally.** Treasury trend,
  production totals, a threat list, open diplomatic threads — update these as
  events happen (a census result comes back, a telegram arrives, an update
  completes) rather than reconstructing them from scratch before every
  decision. This is ordinary application state, not something to ask a model
  to recompute repeatedly.
- **Let the model drill down on demand.** Give it a tool to pull one sector's
  or one unit's full detail, or run a selector-filtered query
  (`how-to-play-empire`'s `references/syntax-advanced.md`), when a specific
  decision needs more than the summary has. Most decisions won't need to.
- **Decide what "current" means before building this.** The gateway's JSON
  output is the ground truth (per `empire-server`), but a summary that's
  stale by one update is a real failure mode in a game where sectors starve
  between checks — the summary layer needs its own invalidation story, not
  just an initial-load story.

## Cadence: what triggers a decision at all

Two different things can trigger a decision, and conflating them is a
likely source of bugs:

- **Scheduled** — "it's been N minutes, or a game update just happened, look
  around and decide what to do next." This covers routine play and should be
  the default, tuned to be cheap and infrequent enough that a 24/7 bot
  doesn't become a 24/7 cost center (see `references/safety-and-fairness.md`
  for why this matters more here than in a typical agent deployment).
- **Event-driven** — "something happened that a scheduled check might not
  notice in time": an attack, a telegram, a sudden treasury drop. Whether a
  bot should interrupt its normal cadence for these, and which events qualify,
  is an open design question with a real tradeoff: react to everything and
  the bot is expensive and jumpy; react to nothing between scheduled checks
  and it plays like it's not paying attention, the way a distracted human
  player would. A reasonable middle ground is a cheap, code-only classifier
  on incoming events that decides whether something is worth an out-of-cycle
  model call at all, rather than routing every server message through the
  model to find out.

## Model tiering

Not every decision is worth the same model. A rough shape:

- **No model** — pure computation (pathfinding, threshold math, ratio-based
  allocation) belongs in code, not a prompt, per SKILL.md's mechanical/
  judgment split. Fodderbot did all of this correctly with 1999 tooling; an
  LLM doing it today would be slower, more expensive, and no more correct.
- **Cheap/fast model** — routine, frequent, low-stakes decisions: continuing
  an exploration pattern, picking which of several viable sectors to
  designate next, drafting a routine status update. Wrong answers here are
  low-cost and easily corrected next cycle.
- **Stronger model** — rare, high-stakes, genuinely hard-to-formalize
  decisions: interpreting a telegram's subtext, deciding whether a military
  build-up nearby is a real threat, drafting a diplomatic message, evaluating
  whether to declare war or accept a peace offer. These happen rarely enough
  that a slower or costlier call doesn't matter, and matter enough that
  getting it wrong does.

This is a design shape to size against real usage once a first version
exists, not a fixed rule — the right split depends on how often each kind of
decision actually comes up in play, which nobody knows yet.

## Continuity across decisions

A model call that starts from nothing each time will repeat mistakes and
lose track of ongoing plans ("I was going to attack sector X once I had
enough armor there" doesn't survive a stateless call). Some form of
persistent memory — a running log of recent decisions and their stated
reasoning, stored the ordinary way this app stores everything else
(Postgres, not a special memory system) — is likely necessary for anything
beyond the initial build-out phase Fodderbot covered. What goes in that log,
how much of it gets replayed into future decisions, and when it's safe to
summarize or discard old entries are open questions a first implementation
will have to answer empirically.
