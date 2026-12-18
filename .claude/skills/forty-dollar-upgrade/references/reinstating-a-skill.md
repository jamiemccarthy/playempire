# Reinstating a deleted skill, and checking a SKILL.md that arrives whole

Read when an upgrade brings back a skill this project deleted, or copies in a
whole `SKILL.md`.

**Reinstating a deleted skill is not just copying it back.** Upstream's
build skills are written for a project that has not built the thing. Arriving
here they need four changes before they are useful, all in `SKILL.md`:

1. **What the description triggers on.** A trigger like "load when starting
   auth on a new Rails 8 project" describes the one situation that will never
   occur here, so the skill sits unloaded through every real question.
   Retrigger it on the files it covers and the questions people actually ask.
2. **What the description claims the project has.** Descriptions often
   enumerate gems, jobs, or gates as things that already exist — "configuring a
   gem that is already here (pagy, flipper, …)", "the four CI gates". Check
   each name against `Gemfile` and `.github/workflows/ci.yml` before keeping
   it. Because the description decides whether the skill loads at all, a wrong
   list both mis-triggers the skill and misinforms whoever it does load for.
3. **The build checklist and the stack assumptions.** Phases of `rails
   generate` and "add these gems" become a table of where each phase's output
   lives, plus the checks that matter when *changing* it; the assumption list
   becomes this project's answers.
4. **The body's claims about its own reference files.** Where a `SKILL.md`
   enumerates what a reference covers, verify each item against that file's
   headings:

   ```bash
   grep -n '^#\{1,4\} ' .claude/skills/<skill>/references/<ref>.md
   ```

   This is worse than a plain missing section. A reader who hits the error,
   consults the index, and opens the reference finds nothing — having been told
   an answer was there. Nothing else catches it: both files classify DRIFTED,
   both look edited, and no pointer is syntactically broken because the *file*
   exists.

Items 2 and 4 are not limited to reinstated skills. A byte-for-byte IDENTICAL
copy in Step 2 imports a wrong description just as silently, and with no diff to
read — so run both checks on any `SKILL.md` that arrives whole.

Leave the reference files alone apart from the ones upstream touched — they
carry code and reasoning that is still accurate, and rewriting them makes every
future upgrade conflict. Say in `SKILL.md` where the project diverged and let
the references stand. Code listings in those references are the exception: `SKILL.md` §
"Code in skills is a change to code" says what to do with each.
