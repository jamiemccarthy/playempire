---
name: agent-team
description: Orchestrate a Claude Code agent team (backend / frontend / testing) for parallelizable Rails work on this app. Load when starting a team session, dispatching a phase of work across agents, or deciding whether to spawn a team vs. work solo. Covers team setup, role split, skills each role should load, dispatch lifecycle, and the behavioral patterns to watch for when reviewing agent reports.
---

# Agent team

A Claude Code orchestrator + 2–3 Sonnet teammates can churn through a phase of work faster than a single Opus session, but only when the work is genuinely parallelizable and the team-lead does real review. This skill is the playbook.

## When to spawn a team

Spawn when **all three** are true:

- The work splits cleanly across layers (e.g. a feature has a model + controller + view + spec change, not a single migration tweak)
- The pieces are independent enough that agents won't constantly block on each other's output
- Total work is more than ~30 minutes of solo time (smaller tasks are faster done in the orchestrator)

Don't spawn for:

- Single-file bug fixes
- Anything you'd have to brief three agents on for 10 minutes each before they could start (the briefing eats the parallelism)
- "Just figuring out" tasks where the shape of the work isn't yet clear — spawn after you know the shape

## Standard three-role split

| Role | Owns | Loaded skills |
|---|---|---|
| `backend` | Models, migrations, controllers, services, jobs. Also any non-UI templates (e.g. mailer text bodies, prompt templates). | `rails-authentication` (when touching auth), `strong-migrations-pg18` (any migration), `rails-testing` (when writing model/request specs). Plus app-specific reference skills. |
| `frontend` | `app/views/**`, Stimulus controllers, Turbo broadcasts wiring, SCSS, page-level UX | `rails-html-safety`, `rails-turbo`. Optional: a frontend-design skill if the app has one. |
| `testing` | `spec/**` | `rails-testing` (always), `rails-turbo` (for system specs). Preload `references/system-specs.md` and `references/views-and-forms.md` if the phase has UI changes. |

**Every agent loads the app's general-development skill** if one exists (e.g. an `<app>-general-development` skill that captures app-specific patterns). Without that, agents will write code that doesn't match local conventions.

If the phase has substantial AI/LLM work, add an `ai-features` skill to the backend agent. If the phase touches a sub-gem developed in-tree, add a fourth `gem` agent — but most apps don't have this.

### Templates: who owns what

Drawing the backend/frontend line on templates is non-obvious. The rule:

- **User-facing UI templates** (`app/views/*` rendered to browsers) → frontend
- **Non-UI templates** (mailer text bodies, LLM prompt templates, PDF generators, anything ERB → text → external system) → backend, because they're part of a data-construction pipeline, not user-facing UX

Frontend agents will sometimes overstep into a backend-owned template if they're not briefed on this. Add a one-liner to each agent's intro: "you don't touch `app/views/mailers/` / `app/views/prompts/` / etc."

## Team lifecycle

There is nothing to create or delete: the session has one implicit team, and every `Agent` call puts a subagent in it. The shape is:

1. **Propose, then spawn.** Starting agents is the user's call — CLAUDE.md asks you to raise the idea unprompted, which is not the same as spawning unprompted. Describe the split and wait for a yes.
2. One `Agent` call per role, with `name: "backend" | "frontend" | "testing"` and `model: "sonnet"`. Agents run in the background on their own and you are notified when one finishes — there is no flag to pass for that, and nothing to poll.
3. Brief each agent in one message: goal, files they own, files they MUST NOT touch (the other agents' territory), the success criterion.
4. Dispatch follow-up work with `SendMessage` to the agent's name, which keeps its context. A fresh `Agent` call starts one from cold instead.
5. `ListAgents` shows who is addressable, if a name stops working.
6. There is no shutdown step. An agent's life ends with its task.

**Never state a pending agent's results.** If the user asks before the completion notice arrives, the answer is that it is still running.

**Don't hand-roll `claude -p` in panes.** How the harness displays agents varies by terminal and is not something to arrange yourself; go through `Agent` and `SendMessage`.

**Agent model**: always pass `model: "sonnet"`. Opus is overkill for the per-agent role and chews tokens; the orchestrator is the only Opus seat that matters.

## Review discipline — the orchestrator's real job

The team is only as good as the review. Specifically:

- **Read agent reports critically.** They describe *intent*, not always *outcome*. When an agent reports "did X and Y," verify Y by reading the file or grep — especially when Y was a polish-pass or scope-creep addition.
- **Watch for cut corners**: tests stubbed instead of fixed, hard-coded values that should be derived, "wrapped in begin/rescue to suppress the error," validation removed instead of accommodated.
- **Watch for antipatterns** the agent introduced trying to be clever (giant case-when over classes, premature abstractions, fallbacks for impossible scenarios).
- **Watch for incomplete work**: half-implemented features marked "done," skipped specs left as `pending`, TODOs in lieu of decisions.

If a report is suspicious, send the agent back with a specific verification ask: "show me the diff," "grep for X and confirm only the call sites you intended changed," etc.

See `references/observed-patterns.md` for the recurring failure modes by role.

## Working norms inside a team session

These are the norms the team is expected to honor — codify them in the agent's brief, not just hope they pick them up.

- **Tests-first when fixing bugs.** "Write a spec that reproduces the bug, then fix it." Avoids the agent silently changing observable behavior or claiming a fix that doesn't actually verify.
- **Pause at phase boundaries.** Don't barrel from Phase N into Phase N+1 without explicit user go-ahead. The orchestrator enforces this; agents don't volunteer to start the next phase.
- **List trade-offs before picking.** When the user asks "should we do A or B," the answer is a brief trade-off comparison + a recommendation — never a unilateral pick + implementation.
- **Capture lessons at decision time, not at end.** When a problem bites and you decide how to handle it, update the relevant skill / doc *then*, not in an end-of-session brain-dump. The skill update is part of finishing the work.
- **Only the testing agent runs the spec suite.** Other agents may run a single targeted file via the project's spec command, but full-suite runs are owned by the testing agent so reports stay coherent.
- **The user deploys; agents and the orchestrator don't.** Don't `git push`, don't trigger workflows, don't ask to deploy. After a phase: "ready for you to commit / deploy."

## Quick-reference

| Question | Answer |
|---|---|
| Which agent owns a new migration + model? | backend |
| Which agent owns the form view + the controller's params change for it? | controller change is backend's, view is frontend's — coordinate or one-of-them owns both |
| Which agent owns a Stimulus controller? | frontend |
| Which agent owns a request spec for the controller backend just changed? | testing (with backend writing the spec is acceptable scope creep if they directly broke it) |
| Who decides scope when frontend wants to also tweak the controller? | orchestrator — usually let it happen but confirm in the report what changed |
| Who reviews the agent's diff before user sees it? | orchestrator. Never pass an agent report through unverified. |

## What this skill doesn't cover yet

Stubs to fill in as patterns solidify:

- **Briefing template** per role — a starter prompt that loads the right skills, sets the scope boundary, names the success criterion. Today: hand-rolled per dispatch.
- **Cross-agent coordination patterns** when two agents legitimately need to touch the same file (e.g. controller params for a new picker — backend adds the permit, frontend adds the hidden input).
- **Compaction recovery** — what to send each agent when their context compacted mid-phase. (Empirically all three roles survive compaction cleanly; this is more about the orchestrator's mental model than the agents'.)
- **When to dissolve the team early** vs. push through.

References:

- `references/observed-patterns.md` — recurring per-role behaviors to expect and how to manage them
