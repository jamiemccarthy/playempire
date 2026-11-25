---
name: rails-base-catchup
description: Pull changes from the rails-base template repo into a forked project — skills, `bin/`, `CLAUDE.md`, `config/`, and any other files the template ships. Load when asked to catch up to rails-base, sync from the template, apply the upstream diff, or check what has changed upstream. Covers locating the upstream repo, classifying each changed file before touching it, which hunks are template-only by definition, building and maintaining this project's adaptation table, and spotting upstream changes that need an account, token, or DNS record only the user can create.
---

# Catching up to rails-base

This project was forked from rails-base. It may have been a recent fork or a
long-ago one; it may have copied files, it may have branched, or the original
fork history may be unknown. The skill's first job is to find the upstream repo
and the sync point, then apply upstream changes with judgment.

## Locate the upstream rails-base repository

First, check the common case: a sibling checkout at `../rails-base`.

```bash
if [ -d "../rails-base/.git" ]; then
  echo "../rails-base"
else
  echo "not found"
fi
```

If a sibling checkout exists, use it. If not, ask the user how to proceed:

- Clone rails-base from GitHub into a temporary or sibling location.
- Point at an existing checkout elsewhere on disk.
- Proceed with a patch file or archive they supply.

Record the chosen path in the notes file under a `Upstream:` heading so the
next round does not re-ask.

For the rest of this skill, `RAILS_BASE` refers to that path. In examples it is
written as `../rails-base`; substitute the actual path.

## Determine the sync point

The sync point is the last upstream commit this project absorbed. It is a
manual marker, not `origin/main` of the upstream repo. Do not assume the tip of
the upstream branch is the right starting point — it may include commits that
were already applied, or it may be behind the true sync point.

Look for previous catch-up notes:

```bash
ls -t working/catchup-rails-base-*.md working/rails-base-catchup-*.md 2>/dev/null | head
```

Notes from rounds before 2026-09-27 are named `rails-base-catchup-*.md`.
Rename any you find to `catchup-rails-base-*.md` (keep the date part), so
`working/rails-base-*.md` lists only upstream handoffs.

If one exists, read it first. Its top section should name the sync-point commit.
If it does not, inspect the file for the last upstream commit it mentions.

If no notes file exists, this is the first catch-up and the sync point has to
be inferred.

Do **not** try to infer it by asking which upstream commit this project's files
match byte for byte. A fork edits nearly every shared file within its first few
months, after which only a handful match at any commit in the history — a flat
count with no peak to read. Two cheaper methods survive that drift:

**Marker files.** List the files each upstream commit *added*, then check
whether this project has them. A file that is absent here puts the sync point
below the commit that added it; the oldest such commit bounds it.

```bash
git -C "$RAILS_BASE" log --oneline --diff-filter=A --name-only -30
```

**Commit subjects and dates.** A fork absorbing upstream work usually reuses the
subject line, so the two logs read side by side line up.

```bash
git log --format='%h %ad %s' --date=short -40
git -C "$RAILS_BASE" log --format='%h %ad %s' --date=short -40
```

The newest upstream subject that also appears in this project's log, on or near
the same date, is the sync point. If neither method is conclusive, ask the user
before proceeding.

Byte-identity still does real work in Step 1 below, where the question is "did
*this file* change here", not "when did we last sync".

Then list upstream changes since the sync point:

```bash
git -C "$RAILS_BASE" diff <sync-point>..HEAD --stat
git -C "$RAILS_BASE" log --oneline <sync-point>..HEAD
```

`HEAD` is the current tip of the upstream checkout, which may include unpushed
local work. If the sync point and `HEAD` have converged, ask which range to use
before continuing.

**Re-check the range before finishing.** A catch-up that spans hours can
outlast the diff it started from. Re-run the `--stat` at the end; if new
commits landed, decide whether to fold them in or leave them for next time, and
say which in the notes.

**Always address rails-base with `git -C "$RAILS_BASE"`.** A `cd` into the
upstream directory that stays in effect makes the next `patch` apply to the
template repo, where every hunk reverse-matches. The tell is `patch` printing
"Ignoring previously applied (or reversed) patch" for every file — that means
wrong directory, not work already done. Clean up with `git -C "$RAILS_BASE"
checkout .` and remove any stray `.rej` files.

## Choose and remember where notes live

The skill writes two kinds of notes:

- `working/catchup-rails-base-<YYYYMM>.md` — what this round applied, rejected,
  and asked the user, with the user's answers.
- `working/rails-base-<topic>.md` — one per bug or learning that belongs
  upstream in rails-base, per § "Do not edit rails-base directly" below.

The round log starts with `catchup-` and the handoffs with `rails-base-`, so
that rails-base can collect every pending handoff across its forks with
`ls ../*/working/rails-base-*.md` without picking up the logs.

The default location is `working/`, because it is gitignored and because this
skill is meant to be run repeatedly over months. If `working/` does not exist,
has been un-gitignored, or the project uses a different scratchpad convention,
ask the user where to put the notes and record that choice under a `Notes
directory:` heading.

## Step 0 — sweep up the last round's leftovers

```bash
find . -name '*.rej' -o -name '*.orig' | grep -v node_modules
```

A previous catch-up can leave these behind, and `.env*` ones are invisible to
`git status` because the gitignore hides them. Read any you find before
starting: a stale `.rej` is an unresolved hunk from last time, and it may
already contain the answer to a question this round is about to re-ask.

Delete them once resolved, so the next round's sweep stays meaningful.

**Then read the previous rounds' notes:**

```bash
ls -t working/catchup-rails-base-*.md working/rails-base-*.md 2>/dev/null | head
```

`working/catchup-rails-base-<YYYYMM>.md` says what the last round applied,
rejected, and left open, and what the user decided when asked. The
`rails-base-<topic>.md` files are bugs handed upstream; each one still present
is either still pending or was never handed over, and each one **absent** since
last time is one rails-base has absorbed — so its subject may well be in the
diff you are about to apply.

**Then check for gaps between rounds.** The diff above only covers commits
after the sync point. If weeks or months passed between the fork and the first
catch-up, or between catch-ups, previous rounds working from a large diff may
have missed sections — a DRIFTED file can have some changes applied and others
skipped.

To check, run the Step 1 classification against the *gap* range
(`<fork-point>..<sync-point>`) instead of the current range. Any file that
classifies MISSED may have sections that were never applied — read its diff
section-by-section, searching the existing skills and code for similar content
before adding (see "Before adding a section" below).

**On a first catch-up, expect this to find things, and budget for it.** A round
run months after the fork routinely turns up whole sections the project never
absorbed — and worse, pointers *into* that missing material, where a skill
promises an answer the reader will not find. Do not read a DRIFTED
classification as "this file is ahead of upstream"; on a first round it more
often means nobody has reconciled it yet.

## Step 1 — classify every changed file before touching anything

This is the step that decides everything else. For each file upstream changed,
is this project's copy byte-identical to upstream's *old* version, different,
or absent?

```bash
cd "$(pwd)"
for f in $(git -C "$RAILS_BASE" diff <sync-point>..HEAD --name-only); do
  if [ -f "$f" ]; then
    base=$(git -C "$RAILS_BASE" show <sync-point>:"$f" | git hash-object --stdin)
    mine=$(git hash-object "$f")
    [ "$base" = "$mine" ] && st=IDENTICAL || st=DRIFTED
  else
    st=ABSENT
  fi
  printf '%-10s %s\n' "$st" "$f"
done
```

Also list what upstream added or deleted outright, which the loop cannot tell
you:

```bash
git -C "$RAILS_BASE" diff <sync-point>..HEAD --name-status | grep -E '^[AD]'
```

IDENTICAL, DRIFTED, and ABSENT describe the *file*, not the sections within
it. A DRIFTED file may have all of the upstream changes applied with local
adaptations, or it may be missing sections entirely — the classification only
says the bytes differ. Read the actual diff to find out which.

## On a large range, list everything before applying anything

When the range runs past roughly ten commits or twenty files, do not work
straight through the steps and save every question for the end. Finish Step 1's
classification, read the per-commit `--stat`, and put a prioritized list of
everything found in front of the user first, grouped by kind, with a
recommendation for each group:

- bugs in app code or config that affect what runs,
- new tooling that needs a decision — an account, a token, a file the project
  may not want at all,
- skill and documentation content,
- project housekeeping.

Get confirmation, then apply in chunks with a commit between them.

The list costs one pass, not two — it is Step 1's classification plus the
`--stat`, and it is most of the notes file you have to write at the end anyway.
What it buys:

- **Scope gets corrected before the work rather than after.** A user reading the
  list can cut a change that is already done and approve a large new skill in
  the same reply. Applying first and asking afterwards gets both of those wrong.
- **A bad hunk stays revertable.** Four commits of a dozen files each means a
  mistake is one `git revert`. One 51-file commit is not.

Below roughly that size, collecting the questions and asking once at the end
(§ "Batch them, ask once") is still the right shape.

## Step 2 — IDENTICAL files: copy is the easy part, reading is the work

Copying is safe as a *mechanism*: nothing local is being overwritten, and a
copy cannot half-apply the way a patch can.

```bash
git -C "$RAILS_BASE" show HEAD:"$f" > "$f"
```

**Re-`chmod +x` anything under `bin/`** — `git show` writes a plain file and
drops the executable bit.

**But identical does not mean the new text belongs here.** rails-base is a
template, so upstream writes for a project that has not made its choices yet.
Whenever a hunk lands here it can arrive carrying:

- a **decision presented as open** that this project settled long ago,
- a **`rails-setup` phase** written as a live instruction,
- a **pointer to a skill this project deleted**,
- a **default this project overrode** — mail provider, Postgres variant, CI
  images — stated as if it were this project's arrangement.

So read the added text and keep only the part that is true here. Both fixes
are usually one sentence: turn an open question into the answer, or turn a live
instruction into a past-tense fact. Do not delete the surrounding passage —
the mechanism it explains is normally still correct.

```bash
git diff -U0 <the files you copied> | grep -E '^\+' | grep -viE '^\+\+\+' \
  | grep -inE 'decision point|D[0-9]\.[0-9]|pick one|choose|undecided|at setup|Phase [0-9]|fill-in slot|PLACEHOLDER|angle bracket|fresh fork|has not (got|written|done)|a project that'
```

The two banner shapes in § "Hunks that are template-only by definition" are the
highest-value hits here — a project past launch should never keep either, and a
byte-for-byte copy re-imports them silently.

**A whole `SKILL.md` arriving this way also needs the two checks in Step 3,
items 2 and 4** — what its description claims the project has, and what its body
claims its own reference files cover. Neither shows up in a grep for template
language, and a copy leaves no diff to read.

That grep is a prompt to look, not a verdict. Most hits are already
conditional — "on a project that has not got the initializer yet, … while that
skill is still present" is correct as written and should stay, because it tells
a reader an answer exists rather than asserting one.

Worked example: `gems.md` came over byte-identical and its new LLM entry read
"the Gemfile ships none. **Pick one** from `gem-shortlist.md`; `ai-features`
covers the gateway." If this project decided against AI features and deleted
the `ai-features` skill, rewrite the entry to state the decision and keep the
shortlist as a what-if.

## Step 3 — ABSENT files: find out why before adding

Three cases, and only one of them is "add the file".

```bash
git log --oneline --diff-filter=D --all -- <path>
```

- **New upstream** (shows as `A` in step 1's `--name-status`, no delete commit
  here) → add it, with any `references/` directory it carries.
- **Deleted here on purpose** → skip the file *and* every hunk that touches it.
  `rails-setup` is the standing case: the one-time fork-to-production runbook,
  deleted at launch. Upstream keeps developing it; none of that lands here.
  A deletion is not always permanent, though — a skill may have been deleted
  while the code it documents is still running. When a deleted skill's
  *subject* is still in the app, surface the choice rather than assuming the
  old delete still stands.
- **Never forked in** → judgment call; ask.

**Reinstating a deleted skill is not just copying it back.** rails-base's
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
future catch-up conflict. Say in `SKILL.md` where the project diverged and let
the references stand.

**Check every claim against the code before writing it down.** Adapting from
memory of what the template said is exactly how a flat-but-wrong statement gets
in.

**"Nothing reads this" needs a grep with no `--include`.** Demoting an upstream
check, dropping a name, or calling a setting unused all rest on that claim, and
the scripts most likely to read an operational name — everything in `bin/` —
have no extension, so an `--include='*.rb' --include='*.yml'` grep cannot see
them. Search the whole tree and filter afterwards.

## Step 4 — DRIFTED files: patch, then read every hunk it applied

**First find out whether part of the range is already in.** A file classifies
DRIFTED whether it drifted locally or absorbed an upstream commit early, and the
two need opposite handling. A partly-applied range is the normal case, not an
edge case: any earlier session that cherry-picked one upstream fix — which is
exactly what a `working/rails-base-<topic>.md` handoff leads to — leaves those
hunks inside the range diff, where they reverse-match, conflict, or worst of all
apply a second time somewhere the context happens to fit.

Two signs that some commits already landed: a commit in *this* project's log
naming an upstream change (`git log --oneline --grep=<topic>`), and a
`working/rails-base-<topic>.md` file that exists or recently stopped existing.

When the range is whole, one patch is right:

```bash
git -C "$RAILS_BASE" diff <sync-point>..HEAD -- <paths> > "$SCRATCH/x.patch"
patch -p1 --no-backup-if-mismatch --batch < "$SCRATCH/x.patch"
find .claude bin config -name '*.rej'
```

**Read the patch's file list before applying it:** `grep '^+++ b/' "$SCRATCH/x.patch"`.
If `<paths>` comes out empty, `git diff` returns the whole range and `patch`
applies it to every file, including ones already handled. Two ways it goes
empty without an error: zsh doesn't split an unquoted `$FILES` into words, and
macOS's bash 3.2 has no `mapfile`. Write the paths out in the command, or in a
bash array, and check that list.

When part of it is already in, apply that file's commits one at a time instead,
skipping the ones already here:

```bash
git -C "$RAILS_BASE" log --oneline <sync-point>..HEAD -- "$f"   # oldest last; read upward
for c in <the commits you want, oldest first>; do
  git -C "$RAILS_BASE" show "$c" -- "$f" > "$SCRATCH/p.patch"
  [ -s "$SCRATCH/p.patch" ] && patch -p1 --batch --no-backup-if-mismatch < "$SCRATCH/p.patch"
done
```

A commit that touched a same-named file in a different directory produces an
empty patch, which the `-s` test skips — worth knowing, because `rails-stack`
and `rails-authentication` both carry a `references/configuration.md`.

`--batch` keeps `patch` from stopping for input on a mismatch.

**Read each `.rej` before treating it as a failure.** A hunk often rejects
because an earlier session already rewrote that passage — the hunk's *content*
can still be wanted even though its context is gone. Decide whether what it adds
applies here, and add it by hand if so.

**Ask what a rejected hunk is an edit *to*.** There is a second cause, at least
as common on a first catch-up, and it points somewhere completely different: a
hunk *in range* can be an edit to content added *below* the sync point that this
fork never absorbed. The context it expects has never existed here, so it
rejects — and hand-applying it would produce edits to a section that is not
there. The thing to go find is the missing material, not a home for the hunk.

The tell is in the hunk header. `@@ -151,12 +308,81 @@` says upstream's file had
grown to 308 lines at that point; if this project's copy is nowhere near that,
the hunk is editing material the fork does not have. Before deciding what to
apply, run the gap check from Step 0 — the Step 1 classification over
`<fork-point>..<sync-point>` — for that one file.

Then `git diff` the applied files and read them. `patch` places text by
context, and upstream context is not this project's context — a hunk can land
cleanly in a section where its claims are false here.

**Diff the heading structure too, not just the content.** When the section
upstream anchored to does not exist here — trimmed long ago, or never forked in
— `patch` matches on the nearest surrounding context and drops the new text into
whatever section *does* exist. Every line applies correctly and `git diff` shows
a clean addition; only the position is wrong, and the meaning changes because
the heading above it is different. A standing caveat filed under a
post-deploy-checklist heading reads as a step to perform after every deploy.

```bash
grep -n '^#\{1,4\} ' <file>   # before and after
```

Ask of each new section whether the heading above it is the one upstream put it
under.

`CLAUDE.md` is the exception: it has usually diverged past any mechanical
merge. Read the upstream diff and decide hunk by hunk. Skip a hunk that adds a
caveat to a section this project's CLAUDE.md does not have — a caveat with no
host paragraph says nothing.

## Build and maintain this project's adaptation table

rails-base is a template that presents decisions as open. A forked project has
already made most of those decisions. On the first catch-up, create a table
that records the project's settled choices so future catch-ups do not have to
re-derive them.

The table belongs in the catch-up notes file, under an `Adaptation table:`
heading. Start from this blank template:

| Upstream assumes | This project |
|---|---|
| Postgres 18 with pgvector | |
| Mail via Resend | |
| Solid Queue / Solid Cache / Solid Cable on the primary DB | |
| Storage is Cloudflare R2, image processor is vips | |
| Sentry and BetterStack are optional | |
| Transactional email via Resend | |

Fill in the right column by reading `CLAUDE.md`, `Gemfile`, `config/`, and the
skills actually present in `.claude/skills/`. If the project uses the rails-base
default for a row, say so explicitly (e.g., "same as upstream"), so it is clear
the row was considered rather than skipped.

On subsequent catch-ups, read the table first. If a newly arrived upstream hunk
assumes one of the left-column defaults, check the table before deciding whether
to apply or adapt it. Update the table when the project's choices change.

If a decision does not match any row, add a new row. If the project later
reverses a decision, update or strike through the old row and note when it
changed.

## Hunks that are template-only by definition

Reject these without agonising. They are all rails-base being a template:

- **Placeholder banners.** "PLACEHOLDER — not the config this app deploys
  with" on `config/deploy.yml`; "fill-in slots until `rails-setup` Phase 6" at
  the top of `deploy-and-verify` and `r2-upload`. This project's copies carry
  real values. Applying these is actively harmful.
- **Anything about `rails-setup` phases** as live instructions. A *past-tense*
  mention ("Phase 5 cleared this off the host") is fine and can stay.
- **`README.md`.** A real project's README is a ground-up rewrite about the app.
  Upstream hunks edit sections this repo no longer has. Read them for facts
  worth stealing, apply nothing.

**The deploy job's repository check is not on this list either — take it.**
`ci.yml`'s deploy `if:` ends with `github.repository != 'jamiemccarthy/rails-base'`.
It exists so the template's own CI can pass, and it is always true in a fork,
so this project still deploys as before. Taking it keeps `ci.yml` in step with
upstream and the next catch-up's diff smaller.

**`.opencode/` is not on this list — take it.** It is easy to mistake for
template-only, because a project that never opens opencode sees no effect from
it. Take it anyway. `.opencode/plugins/deny-secret-reads.ts` is the second copy
of the command guard that keeps secret values out of the transcript, and its
whole point is that the protection does not depend on which editor someone
opens the repo in. A fork carrying only `.claude/hooks/deny-secret-reads.py`
has no guard at all the first time anyone tries opencode, and nothing announces
that. The same goes for `.opencode/opencode.json`'s `permission` block, which
is the counterpart to `.claude/settings.json`'s Read denials.

Two rules when a change lands in either copy:

- **Apply it to both.** They are hand-ported and share no source, so an
  upstream hunk touching the path pattern, the safe-verb list, the segment
  splitting, or the heredoc handling has a counterpart in the other language.
  Applying one and not the other leaves the repo protected in one editor and
  open in the other.
- **Run both suites afterwards**, and check the counts line up. The opencode
  suite also runs its grep-tool cases (`GREP_MUST_BLOCK` and
  `GREP_MUST_ALLOW`), which have no Claude Code copy, so its total should be
  the Claude Code total plus those:

  ```bash
  .claude/hooks/test_deny_secret_reads.py    # Claude Code
  bun .opencode/test/deny-secret-reads.ts    # opencode
  ```

  Differing counts mean a case landed in one suite only. Adapt
  `.opencode/opencode.json` the way you would any config file — a fork may add
  its own `references` or `mcp` block, and its `lsp` command has to match how
  this project runs `ruby-lsp` — but leave the `permission` denials alone
  unless the set of secret paths itself changed, and never widen
  `*.kamal/secrets` / `*.kamal/secrets.*` into a single `*.kamal/secrets*`,
  which would block the committed `secrets-common` and break ordinary setup
  work.

## Not every section applies to a forked project

A fork that diverged months ago has already made decisions the template still
presents as open. Before applying a section, ask whether it references
infrastructure the project doesn't have (cable monitoring is opt-in), a pattern
the project already follows (note the existing code rather than restating), a
build instruction for something already built (a `rails generate` phase is past
tense here), or a tool-specific workflow (`AskUserQuestion` is a Claude Code
tool — say "ask the user" instead). Skip or adapt accordingly, and record the
decision in the notes file.

## Before adding a section: check whether it's already here

Upstream changes may have originated from this project — a learning found here,
cleaned up, and sent upstream. The text coming back may restate something
already in a skill, model, or helper, in different words or a different file.
Search broadly before adding:

```bash
grep -riE '<key terms from the section>' .claude/skills/ app/
```

A hit doesn't mean "skip" — the existing version may be less detailed or in
the wrong place. But it means "read what's there first" and adapt rather than
paste.

## When an upstream change needs something only the user can provide

Some upstream changes are not finished when the files are in place. A new
script wants a credential that does not exist yet. A new setting wants a DNS
record, a GitHub secret, or an account with a service this project has never
used. You cannot create any of those, and the catch-up is not done until the
user has decided about each one.

Nothing announces these. They arrive as an ordinary diff hunk, and the file
that mentions them is usually documentation rather than code, so nothing breaks
and no test fails.

### Finding them

| Look at | A change here can mean |
|---|---|
| `.env.example` gained a name | a new local credential or setting |
| `config/deploy.yml` under `env: clear:` / `env: secret:` | a new production variable, which also needs a GitHub environment secret |
| `.github/workflows/*.yml` referencing a new `secrets.X` | a new GitHub secret |
| `Gemfile` gained a gem that reads a key at boot | an account, a credential, *and* a dummy value for the Docker build |
| A new script under `bin/` | read its header comment — it states what it expects |
| Prose naming a service the project has never used | an account signup |

```bash
bin/secrets diff .env .env.example
bin/secrets diff .kamal/secrets .env
git -C "$RAILS_BASE" diff <sync-point>..HEAD -- \
  .env.example config/deploy.yml .github/workflows/ Gemfile
```

`bin/secrets diff` is the sharpest of these, because it compares what the
project *has* against what the template says it should have. Read a name that
appears only in `.env.example` as a question to answer, not as drift to ignore.

### Then decide which of three things it is

Do this before writing anything to the user:

1. **Does not apply here.** The upstream change assumes a service or an
   arrangement this project does not use. Record the reason in the notes file
   and move on — do not ask.
2. **Applies, and you can do it.** Documenting a name in `.env.example`,
   writing a public value with `bin/secrets set`, adding a row to a table.
   Just do it and say you did.
3. **Applies, and only the user can do it.** Creating an account, minting a
   token, adding a DNS record, pasting a real secret into a file. This is the
   case that needs an ask.

### What a request the user can act on contains

Four parts. Anything less sends them off to research it themselves, which was
the work you were supposed to do:

- **Why this project needs it** — the concrete thing it buys *here*, not the
  upstream rationale restated. "Catches a firewall that exists but is attached
  to no server" beats "enables the API check."
- **How to get it** — the exact place, and the narrowest permission that works.
  A read-only token is worth naming as read-only.
- **Where it goes** — which file, which name, and who writes it. Real secrets
  are the user's to paste (§ Secrets in CLAUDE.md); public values you can write
  yourself with `bin/secrets set`.
- **What declining costs** — what stops working, or what stops being checked.
  Say plainly when declining is a reasonable choice; several of these are
  genuinely optional and the user should not have to guess which.

Then ask. Do not assume the answer in either direction — not "they'll want
this" and not "this is probably overkill."

### The quiet kind is the one to watch for

The dangerous shape is a missing credential that makes a tool do *less* rather
than fail: it still runs, still prints mostly green, still exits 0, and quietly
skips the check the credential exists for. A tool that errors will get fixed the
first time someone runs it. A tool that silently narrows its own scope will not,
and the gap it was supposed to close stays open indefinitely.

`bin/check-origin-firewall` is worth reading as the shape to copy. Without
`HCLOUD_TOKEN` it cannot read the firewall rules, so it says so in a line
`--quiet` does not suppress and exits 2 — could-not-determine, not a pass. If a
fork's copy of a tool reports success for work it skipped, that is the bug.

So when a new tool has an optional input, find out what it stops doing without
it, and put *that* in the ask rather than "optional."

### Batch them, ask once, and record the answer

Collect these while working and put them at the end, together. Stopping at the
first one leaves the rest of the catch-up unapplied while the user answers a
question about a Hetzner token. (On a large range, § "On a large range, list
everything before applying anything" moves this to the front instead — the
questions are still batched, just batched before the work.)

Write down the decision **either way**. A "no" is a project decision, not an
absence of one, and if it lives only in the conversation the next round
rediscovers the same gap and asks again. The notes file is the minimum; if the
answer is durable — "this project will not use X" — it belongs in CLAUDE.md
where the next session reads it without being told to look.

## Reconcile CLAUDE.md and the skills index

### Check pointers into CLAUDE.md

Skills routinely point at CLAUDE.md — "recorded in CLAUDE.md § Project
environment", "document it under Infrastructure State". Those pointers rot in
both directions: this project's CLAUDE.md gets reorganised, and upstream writes
new ones against *its* CLAUDE.md, which is laid out differently. Nothing checks
them, and a wrong pointer sends a reader to a section that does not exist.

```bash
grep -rn 'CLAUDE\.md' .claude/skills/ | grep -vE 'rails-base-catchup'
grep -n '^## ' CLAUDE.md
```

Read the two lists against each other. A claim that CLAUDE.md *records* a
specific thing is worth opening CLAUDE.md to confirm, not just matching the
heading.

### Reconcile the skills table

`ls .claude/skills/` is what the project has; CLAUDE.md's "Gotchas — where to
look" table is a hand-written index of it, and nothing reconciles the two. A
skill missing from the table is a skill that mostly does not get loaded, and a
row naming a deleted skill sends a session looking for a file that is not
there.

Diff the two lists on every catch-up. The project's own CLAUDE.md is
authoritative for what this project has; rails-base's CLAUDE.md shows the
upstream shape and may suggest newly added skills that should be adopted here.
If the project deleted a skill on purpose, the row should also be gone or
annotated.

## Do not edit rails-base directly

This skill is written for the forked project. If you discover a bug in
rails-base itself, capture it in a `working/rails-base-<topic>.md` handoff file
rather than editing the upstream checkout. Describe exactly which file to
change, what to add or remove, and why. Mention the file's existence to the
user at the next pause point so they can pass it to a rails-base session.

## Step 5 — verify by running what just arrived

Not an afterthought and not the user's job. New scripts are the cheapest check
in the round and they find things no amount of reading the diff would. On one
catch-up these commands turned up four separate problems: a newly arrived script
that failed outright on this project's `config/deploy.yml`, three names with
empty values, a live credential in the Kamal secrets file that nothing consumes,
and a variable the example file never documented.

```bash
bin/secrets lint .env
bin/secrets lint .env.example
bin/secrets diff .env .env.example     # exits 1 on any difference, which is normal
```

For scripts that depend on environment variables, use `dotenv <command>`
instead of `set -a; . ./.env` — the `dotenv-rails` binstub loads `.env` into a
child process without the file being named on the command line, so the secret
hook allows it.

Run those checks without a label in front. The hook judges each `;`-separated
segment on its own, so an `echo "### lint .env"` ahead of an otherwise allowed
`bin/secrets` call blocks the whole line. See the `rails-secrets` skill's
`references/audit.md` § "Write patterns that don't spell the protected paths".

## Finish by writing down what you found

Two files:

- `working/catchup-rails-base-<YYYYMM>.md` — what was applied, what was
  rejected and why, and every decision that went to the user **with the user's
  answer**, including the noes. The previous round's file is the fastest way to
  see what has already been argued out, and it is the only thing standing
  between the next round and re-asking a settled question.
- `working/rails-base-<topic>.md` — one per bug that belongs **upstream**.
  Never edit rails-base directly (§ "Do not edit rails-base directly"): name
  the file to change, the fix, and why. Mention it to the user at the next
  pause point.
