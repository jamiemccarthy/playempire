# Fairness, guardrails, and cost risk

The depth layer behind SKILL.md's "The bot is just another gateway session"
and closing sections — why these constraints matter and what shape they
should take, ahead of any implementation existing to enforce them.

## No privileged reads

A bot country's Ruby-side code runs inside the same Rails app as everything
else, with a database connection that can see every country's data. That's
exactly the situation Fodderbot's own author flagged as a risk in the
project page: a debug interface with real access "could be used by a local
player in the same game to cheat." The same caution applies here, with
higher stakes, because a bot playing against real humans that quietly reads
another country's sectors, unread telegrams, or fleet positions straight out
of Postgres isn't a debugging convenience — it's cheating, and it makes every
game the bot plays in illegitimate the moment anyone finds out.

The rule this implies: a bot's view of the world should be constructed the
same way a human's is — by issuing commands through its gateway session
(`empire-server`) and reading the response — never by a shortcut through the
database that a human player couldn't also take. If a decision needs
information, the bot should be able to name the in-game command that would
reveal it.

## BTU/ETL parity

The gateway sessions documented in `empire-server` already throttle how much
any one country can do — BTUs per command, ETL per day. A bot session should
be subject to the same throttle a human's would be, not a special unlimited
lane. This is partly a fairness argument (the same one as above) and partly
a safety one: a decision loop with a bug that spawns commands in a tight
loop is far less dangerous if it's rationed the same way a panicked human
mashing keys would be.

## Guardrails against irreversible mistakes

Several Empire mistakes are genuinely irreversible or slow to recover from:
starvation kills population outright, an empty treasury disables commands
that cost money, and a declaration of war is a real commitment that's hard
to walk back diplomatically even if it's mechanically reversible. A model
occasionally being wrong is expected and tolerable for routine decisions; it
is not tolerable for these.

The pattern worth designing in from the start is a **deterministic check that
runs regardless of what the model decided**, not a check the model is asked
to run on itself — the same reasoning as the mechanical/judgment split in
SKILL.md, applied to safety instead of cost. Concretely: before a command
that would move food away from a sector already low on it, or spend past
some fraction of treasury, or issue a `declare war`, a plain code check
either blocks it or requires it to be flagged explicitly rather than
executed silently. What the exact list of guarded actions should be is worth
revisiting once a first version exists and produces real examples of what
goes wrong.

## Evaluating play quality

There's no existing benchmark for "how good is this Empire bot," and
Empire's slow real-world pace — updates on the order of once a day in a
typical game, not once a second — rules out the fast iterate-and-measure
loops that work for most RL-style agent evaluation. Two things are more
tractable than "does it win":

- **A capability floor**, using Fodderbot's own three delivered goals as the
  baseline to match before attempting anything harder: can the bot explore
  and expand its territory, keep production running, and route goods
  competently, without starving itself or going bankrupt. This is entirely
  checkable from game state, no human judgment required.
- **Human review of transcripts** for anything involving judgment —
  diplomacy, war decisions, how it responds to being attacked — before
  trusting the bot unsupervised in a game with real human players on the
  other side. This will likely stay a mostly qualitative, human-reviewed
  process for a long while, not something that gets automated away early.

## Cost risk is a first-class constraint here, not an afterthought

This project's own `CLAUDE.md` already flags that Empire's real-time nature
means the world keeps ticking, and background polling keeps running, even
with nobody playing — that's why the Neon database never idles down and why
a paid plan is budgeted for regardless of traffic. A bot with a careless
decision cadence is the same problem with a real per-call price tag attached:
a country that's "always on" and checks in too often runs up LLM API costs
the same way careless polling runs up hosting costs, except every wasted
cycle costs money directly rather than just capacity. Cadence design
(`references/agent-architecture.md`) isn't just a latency or quality
question for this project — it's the primary cost control.
