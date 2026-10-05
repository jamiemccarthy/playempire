# Observed agent-team patterns

What each role tends to do well, where they overstep, and where their reports under-describe what actually changed. Drawn from multi-week sessions running a 3–4 Sonnet team on a Rails app.

## Backend

**Generally reliable.** Stays in lane, handles complex multi-file changes (migration + model + service + job) coherently, calls out when a change has implications outside its territory.

**Watch for:**

- **Writes specs for code they just broke.** Acceptable scope creep when the break is theirs to fix, but the orchestrator should still confirm the spec exists and actually exercises the changed behavior (sometimes the spec is a smoke test that would pass regardless).
- **Half-finished migrations.** A migration that `add_column`s but doesn't backfill, or a model change that doesn't update the corresponding factory. Verify both halves landed.
- **Will skip the tests-first norm** unless it's in the brief. If you want "write a failing spec, then fix it," say so explicitly.

## Frontend

**Highest-quality polish work** — when given a clear visual goal, frontend produces tight Stimulus controllers, well-scoped SCSS, and Turbo wiring that mostly Just Works.

**Watch for:**

- **Silent scope creep into backend.** Frontend will often modify controller permit-lists, model callbacks, or factory defaults when their feature depends on it. Usually correct — they're catching real gaps — but the reports under-describe these changes. After a frontend pass, **grep the diff** for files outside `app/views/`, `app/javascript/`, and `app/assets/` and verify each.
- **Polish-pass changes are particularly under-described.** "Tightened up the modal close animation" can hide a removal of a callback guard, a rename of a CSS variable used elsewhere, or a Stimulus action reattachment that breaks unrelated specs. Always diff after a polish report.
- **Touches non-UI templates if not told otherwise.** If your app has `app/views/mailers/` or `app/views/prompts/` (text templates), brief frontend explicitly that those are off-limits. They look like views and frontend will treat them as such.

## Testing

**Most reliable reporter** of the three. Reports tend to accurately describe what was tested and what passed/failed. Stays cleanly in `spec/`.

**Watch for:**

- **Will skip a failing spec rather than fix the underlying code** if not given clear ownership of "is this a spec bug or a code bug." When the testing agent says "skipped this test because X," interrogate X — sometimes X is a real code bug and the skip is masking it.
- **Mocks where integration would be safer.** If the testing agent reaches for `allow(...).to receive(...)` on internal code, ask whether a factory-built real object would work instead. External APIs and slow operations are legitimate stubs; internal collaborators usually aren't.
- **JavaScript clicks or value-setting in new system specs** (`page.execute_script("arguments[0].click()", ...)`, setting `.value` from a script) where Capybara's own `click_button` / `fill_in` would do. The stand-ins hide real bugs — no scroll into view, no wait for a covering modal to close, one `input` event instead of one per keystroke, no `maxlength`, and dispatched keys with no default action. If the agent says real input was being dropped, ask whether the Chrome driver turns off `password_manager_leak_detection` (`rails-turbo` skill, `references/system-specs.md`).

## Every role

**Survive context compaction cleanly.** After compaction they may re-announce prior work — acknowledge, don't re-dispatch.

**Reports describe intent, not outcome.** This is the single most important orchestrator habit: read the report, then verify by file read / grep / re-run the relevant spec. The agents aren't lying — they're describing what they tried to do. The diff is the truth.

**Don't follow up on lessons unless asked.** If a narrow fix surfaces a broader pattern worth capturing in a skill or doc, the agent rarely volunteers to write it up. The orchestrator either captures it themselves or sends a follow-up dispatch.

## Failure modes by symptom

| Report says... | Verify by... | Common gap |
|---|---|---|
| "Added the new field and updated the spec" | `git diff` the spec file | Spec only asserts the field exists, not that it works |
| "Polished the modal animation" | `git diff --stat` then read every non-CSS file changed | Stimulus controller reattachment, removed callback guard |
| "Fixed the failing spec" | Run the spec; also run the suite | Fix was a `pending` annotation or a brittle `wait:` bump |
| "Implementation complete" before a "real" verification step | Run the user-facing flow end-to-end if possible | Half of the feature works; the new-record path is broken |
| "Added the migration" | Run `db:migrate:status`; check the model factory | Schema changed; factory still produces old shape |

## Orchestrator anti-patterns

Things the team-lead does that wastes the team's time:

- **Dispatching the next phase before the current phase's review is done.** The team's diffs pile up; review costs balloon; one agent's bad change cascades.
- **Re-explaining the same thing to multiple agents.** If three agents need the same brief, write it once and paste, don't re-author per-agent.
- **Accepting "looks good to me" reports without verification.** Especially common when tired late in a session. The diff is small enough; read it.
- **Vague follow-up dispatches.** A `SendMessage` that says "keep going" or "tidy up" invites unrequested work. Each follow-up names its task and its stopping point.
- **Spawning a team for work that turns out to be a single-file fix.** If the first dispatch reveals the work is smaller than expected, stop dispatching to the team and continue solo. Sunk-cost-fallacy on the team setup is a real failure mode.
