---
name: forty-dollar-upgrade
description: Pull changes from the forty-dollar-rails template into a project built from it — skills, `bin/`, `CLAUDE.md`, `config/`, and any other files the template ships — and report learnings that belong in the template as GitHub issues. Load when asked to upgrade from forty-dollar-rails, catch up to or sync from the template, apply the upstream changes, check what has changed upstream, or report something upstream. Covers starting from upstream's copy of this skill, checking that skill text about code matches this project's code before it lands, upstream's notes (`bin/upgrade-notes`) and `bin/check-skills`, fetching the template as a git remote, finding the last upstream commit absorbed, classifying each changed file before touching it, code listings in skills, which hunks are template-only by definition, recording this project's own choices in `.forty-dollar-rails.json`, spotting upstream changes that need an account, token, or DNS record only the user can create, and filing a scrubbed issue upstream.
---

# Upgrading from forty-dollar-rails

This project was made from the forty-dollar-rails template, called "upstream"
below. It may have been made recently or long ago, with GitHub's "Use this
template", a clone, or copied files. The skill's first job is to fetch upstream
and find the last upstream commit this project absorbed (the sync point), then
apply what changed since then, with judgment.

**Where upstream offers a choice, this project has made it, and the other
options are closed.** Its skills and docs describe what it does and never
mention the alternatives, so upstream changes about an option it did not take
are skipped, not adapted (Step 1b).

## The rule that matters most: text about code is a claim about this project's code

A skill passage that says what the app does ("the views read the site key
through a helper", "mail jobs don't log their arguments") is a statement about
this project's code. Upstream changes such a passage because it changed its
recipe, often to fix a bug, so each change is a question for this project:
does our code do this?

Answer it from the code before the text lands, and end in one of three places:

1. **The code already does it.** Take the text.
2. **The code doesn't, and should.** Change the code first, with a spec that
   fails before the change and passes after; then take the text, in the same
   commit. A change to how the app behaves goes to the user first, in the list
   at the start of the round (§ "On a large range, list everything first").
3. **The code does it differently, on purpose.** Write the text to describe
   what this project's code does, or leave the passage out, and record the
   difference under `adaptations` in `.forty-dollar-rails.json`.

**Never land text that describes code the project doesn't have.** Docs that say
a bug is fixed while the code still has it are the worst result an upgrade can
leave: the next session reads them, believes them, and stops looking. The spec
suite doesn't catch it, because specs don't read skills.

A hunk inside a code block is the same question in another form: it proposes a
change to a file (§ "Code in skills is a change to code").

These find the passages for you. Use all of them, then read what is left:

- **`bin/upgrade-notes <sync-point> <target>`** lists upstream's notes for the
  range. A note of kind `bug` says what to look for, and its status says
  whether this project has the problem (TO DO) or not (DONE, N/A).
- **A `<!-- forty-dollar-claim: ... -->`** after a passage states what it says about the
  code, in a form `bin/check-skills` checks. A false claim is an error. Fix it
  with outcome 2 or 3, never by deleting the claim.
- **`bin/check-skills --new-since <the commit before this round>`** lists class,
  method and setting names in newly added text that the code doesn't contain.
- **Any added line that names a file, class, method, job, column or setting**
  is one of these passages, marked or not.

Keep a table as you go, in the scratchpad, and put it in the round's log. A row
with no outcome means the round isn't finished:

| Upstream change | What the text says the code does | What our code does (file:line, or the grep) | Outcome |
|---|---|---|---|
| reCAPTCHA key from one helper | views call `recaptcha_site_key` | `sessions_controller.rb:8` sets `@recaptcha_site_key` in `new` only | 2: fixed, with a request spec |

## Fetch upstream

Upstream is a public GitHub repository, fetched as a git remote of this one.
No other checkout and no authentication are needed.

```bash
git remote get-url forty-dollar-rails 2>/dev/null \
  || git remote add forty-dollar-rails https://github.com/jamiemccarthy/forty-dollar-rails
git fetch forty-dollar-rails
```

If `.forty-dollar-rails.json` names a different `upstream` URL, such as
someone's own copy of the template, add that URL as the remote instead.

A project made with "Use this template" shares no history with upstream. That
doesn't matter here: `git diff <a>..<b>` compares any two commits, whatever
their ancestry. Every upstream reference below is a commit SHA or
`forty-dollar-rails/main`, read with `git show <sha>:<path>`, so nothing ever
runs in another directory.

## Start from upstream's copy of this skill

This skill, the two scripts it runs and the format they read belong to
upstream. A project takes them whole every round and doesn't edit them;
anything particular to the project goes in `.forty-dollar-rails.json`. So the
copy to follow is upstream's newest, which may know about mistakes this one
doesn't. First pick the target, normally the tip, and note its SHA, because
`forty-dollar-rails/main` moves on the next fetch:

```bash
git rev-parse forty-dollar-rails/main     # <target>
git diff --stat <target> -- .claude/skills/forty-dollar-upgrade bin/check-skills bin/upgrade-notes \
  docs/upgrading/README.md docs/upgrading/options.yml
```

If that prints anything, bring those paths in whole before doing anything else
(leave out any that `<target>` doesn't have yet, or `git checkout` refuses them
all):

```bash
git checkout <target> -- .claude/skills/forty-dollar-upgrade bin/check-skills bin/upgrade-notes \
  docs/upgrading/README.md docs/upgrading/options.yml
```

Then **read the new `SKILL.md` in full and follow it instead of this text.**
Commit those files on their own, as the round's first commit. If the diff
showed edits this project made to its copy, move what is still true into
`.forty-dollar-rails.json` first, and say so in the round's log.

## Determine the sync point

The sync point is the last upstream commit this project absorbed. It is a
recorded marker, not the tip of `forty-dollar-rails/main`, which may be well
past it.

Read it from `.forty-dollar-rails.json` (§ "The upgrade's record"):

```bash
ruby -rjson -e 'puts JSON.parse(File.read(".forty-dollar-rails.json")).dig("synced_to", "commit")'
```

If the file is missing, or has no `synced_to`, infer the sync point with
`references/sync-point.md`, and ask the user before going on if nothing there
is conclusive.

The range is the sync point to the target noted above:

```bash
git diff <sync-point>..<target> --stat
git log --oneline <sync-point>..<target>
```

If the range is empty, there is nothing to apply.

**Re-check the range before finishing.** An upgrade that spans hours can
outlast the diff it started from. `git fetch forty-dollar-rails` again at the
end; if new commits landed, decide whether to fold them in or leave them for
next time, and say which in the round's log.

## The upgrade's record

Two places, both in this repository.

**`.forty-dollar-rails.json`**, at the project root, holds the state the next
round starts from:

```json
{
  "upstream": "https://github.com/jamiemccarthy/forty-dollar-rails",
  "synced_to": {"commit": "<full upstream SHA>", "date": "YYYY-MM-DD"},
  "options": {"mail": "brevo", "pgvector": "without"},
  "adaptations": {
    "Postgres 18 with pgvector": "same as upstream",
    "Mail via Resend": "Brevo, over SMTP"
  },
  "decisions": [
    {"date": "YYYY-MM-DD", "decision": "Will not use Cloudflare R2; files stay on local disk."}
  ],
  "notes": "Free text for anything that fits no other field."
}
```

- `synced_to` is upstream's commit, not this project's.
- `options` holds the value this project took for each option in
  `docs/upgrading/options.yml`, in a form the scripts read. Fill it the first
  time from `bin/check-skills --detect-options`, checking each value;
  `bin/check-skills` warns whenever it and the code disagree.
- `adaptations` is § "Build and maintain this project's adaptation table".
- `decisions` holds every answer the user gave that a later round would
  otherwise ask again, the noes included.

`rails-setup` writes the file when a project starts. Suggest committing it,
since that is what lets it survive a new laptop or a second developer. It is
not required: if the user would rather keep it out of git, add it to
`.gitignore` and say that a round run on another machine will have to infer the
sync point again.

**The upgrade commit's message** is the round's log. Subject
`forty-dollar-upgrade: <old short SHA>..<new short SHA>`, so the search in §
"Determine the sync point" finds it. Body: what was applied, what was rejected
and why, every question that went to the user with the answer, and whether
commits that landed upstream mid-round were folded in. A round committed in
chunks gives each chunk a subject with the same prefix, and the last carries the
whole log.

## Step 0 — sweep up the last round's leftovers

```bash
find . -name '*.rej' -o -name '*.orig' | grep -v node_modules
```

A previous upgrade can leave these behind, and `.env*` ones are invisible to
`git status` because the gitignore hides them. Read any you find before
starting: a stale `.rej` is an unresolved hunk from last time, and it may
already contain the answer to a question this round is about to re-ask.

Delete them once resolved, so the next round's sweep stays meaningful.

**Then read the last round's record:** `.forty-dollar-rails.json` and the
recent upgrade commits.

```bash
git log --grep='^forty-dollar-upgrade:' --format='%h %ad %s%n%b' --date=short -3
```

They say what the last round applied, rejected and left open, and what the user
decided when asked.

**Then check what this project reported upstream** (§ "Report what belongs
upstream as an issue"):

```bash
gh issue list --repo jamiemccarthy/forty-dollar-rails --author @me --state all --limit 30
```

An issue closed since the last round was most likely fixed by a commit in the
range about to be applied; the issue links the closing commit. If this project
worked around the problem locally in the meantime, the workaround may now
conflict with the fix or be redundant. Skip this check if `gh` isn't set up; it
is a hint, not a requirement.

**Then check for gaps between rounds.** The diff above only covers commits
after the sync point. If weeks or months passed between the project's start and the first
upgrade, or between upgrades, previous rounds working from a large diff may
have missed sections — a DRIFTED file can have some changes applied and others
skipped.

To check, run the Step 1 classification against the *gap* range
(`<starting commit>..<sync-point>`, the starting commit being the tree match
above) instead of the current range. Any file that
classifies MISSED may have sections that were never applied — read its diff
section-by-section, searching the existing skills and code for similar content
before adding (see "Before adding a section" below).

**On a first upgrade, expect this to find things, and budget for it.** A round
run months after the fork routinely turns up whole sections the project never
absorbed — and worse, pointers *into* that missing material, where a skill
promises an answer the reader will not find. Do not read a DRIFTED
classification as "this file is ahead of upstream"; on a first round it more
often means nobody has reconciled it yet. A section about an option this project
did not take was removed on purpose; leave it out.

## Step 1 — classify every changed file before touching anything

This is the step that decides everything else. For each file upstream changed,
is this project's copy byte-identical to upstream's *old* version, different,
or absent?

```bash
for f in $(git diff --no-renames <sync-point>..<target> --name-only); do
  if [ -f "$f" ]; then
    base=$(git show <sync-point>:"$f" | git hash-object --stdin)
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
git diff --no-renames <sync-point>..<target> --name-status | grep -E '^[AD]'
```

IDENTICAL, DRIFTED, and ABSENT describe the *file*, not the sections within
it. A DRIFTED file may have all of the upstream changes applied with local
adaptations, or it may be missing sections entirely — the classification only
says the bytes differ. Read the actual diff to find out which.

**Save the list: it is the round's ledger.** Write it to a file in the
scratchpad, and by the end give every row what happened to it: applied,
adapted (how), skipped (why), or already here. The round isn't finished while
a row is blank, and the skipped rows go in the round's log. A file dropped
without a word is how a whole new section goes missing.

## Step 1b — skip changes about options this project did not take

Check the range against the project's choices (`options` in
`.forty-dollar-rails.json`, and § "Build and maintain this project's adaptation
table") and skip every commit, file, and hunk that concerns
only an option it did not take, however useful it looks: a fix to code this
project doesn't run fixes nothing, and the text costs tokens in every session
that loads it. If the project ever reverses a choice, upstream still has every
option. Still take changes to anything the options share, and ask about a choice
upstream introduced after the sync point, which is still open. Don't ask about
the skips; list them in the round's log. A project that has finished
`rails-setup` also skips every change to that skill, and every hunk elsewhere
that only serves it, without mentioning them to the user. After applying,
`bin/check-skills` warns about every mention left of an option the project
didn't take.

## On a large range, list everything first, then read and apply in chunks

When the range runs past roughly ten commits or twenty files, do not work
straight through the steps and save every question for the end. Finish Step 1's
classification, run `bin/upgrade-notes <sync-point> <target>`, read the
per-commit `--stat`, and put a prioritized list of everything found in front of
the user first, grouped by kind, with a recommendation for each group:

- bugs in app code or config that affect what runs,
- new tooling that needs a decision — an account, a token, a file the project
  may not want at all,
- skill and documentation content,
- project housekeeping.

Get confirmation. Then **read and apply one chunk at a time**, not the whole
diff and then the whole patch. A chunk is one upstream note with the commits
it covers, or a few commits on one subject. For each: read its commit messages
and hunks, settle its questions about the code (§ "The rule that matters
most"), apply it, run `bin/check-skills`, commit, and only then read the next.
Take bugs first, then tooling, then docs. Reading a hunk next to the commit
message that explains it is what makes its meaning for this project's code
visible; reading 75 files in one pass hides it.

The list costs one pass, not two — it is Step 1's classification plus the
`--stat`, and it is most of the round's log you have to write at the end anyway.
What it buys:

- **Scope gets corrected before the work rather than after.** A user reading the
  list can cut a change that is already done and approve a large new skill in
  the same reply. Applying first and asking afterwards gets both of those wrong.
- **A bad hunk stays revertable.** Four commits of a dozen files each means a
  mistake is one `git revert`. One 51-file commit is not.

Below roughly that size, collecting the questions and asking once at the end
(`references/user-only-changes.md` § "Batch them, ask once") is still the right shape.

## Step 2 — IDENTICAL files: copy is the easy part, reading is the work

Copying is safe as a *mechanism*: nothing local is being overwritten, and a
copy cannot half-apply the way a patch can.

```bash
git show <target>:"$f" > "$f"
```

**Re-`chmod +x` anything under `bin/`** — `git show` writes a plain file and
drops the executable bit.

**But identical does not mean the new text belongs here.** Upstream is a
template, so upstream writes for a project that has not made its choices yet.
Whenever a hunk lands here it can arrive carrying:

- a **decision presented as open** that this project settled long ago,
- a **`rails-setup` phase** written as a live instruction,
- a **pointer to a skill this project deleted**,
- a **default this project overrode** — mail provider, Postgres variant, CI
  images — stated as if it were this project's arrangement.

So read the added text and keep only the part that is true here. Both fixes
are usually one sentence: turn an open question into this project's answer,
dropping the other options, or turn a live instruction into a past-tense fact.
Unless it is about an option this project did not take, do not delete the
surrounding passage — the mechanism it explains is normally still correct.

```bash
git diff -U0 <the files you copied> | grep -E '^\+' | grep -viE '^\+\+\+' \
  | grep -inE 'decision point|D[0-9]\.[0-9]|pick one|choose|undecided|at setup|Phase [0-9]|fill-in slot|PLACEHOLDER|angle bracket|fresh fork|has not (got|written|done)|a project that|alternative|if you (use|chose|pick)'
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
the `ai-features` skill, delete the entry.

## Step 3 — ABSENT files: find out why before adding

Three cases, and only one of them is "add the file".

```bash
git log --oneline --diff-filter=D --all -- <path>
```

- **New upstream** (shows as `A` in step 1's `--name-status`, no delete commit
  here, not skipped in Step 1b) → add it, with any `references/` directory it
  carries.
- **Deleted here on purpose** → skip the file *and* every hunk that touches it.
  `rails-setup` is the standing case: the one-time fork-to-production runbook,
  deleted at launch. Upstream keeps developing it; none of that lands here.
  A deletion is not always permanent, though — a skill may have been deleted
  while the code it documents is still running. When a deleted skill's
  *subject* is still in the app, surface the choice rather than assuming the
  old delete still stands.
- **Never forked in** → judgment call; ask.

**"The project already does this" has to be checked setting by setting.** An
upstream file can do the same job as one the project has under another name: a
driver setup, an initializer, a helper. Before skipping it, list every setting the
upstream file makes and find each one in the project's version. Record in
`.forty-dollar-rails.json` what the project doesn't carry over. A missing setting
is often the reason upstream changed the file, such as a workaround for a new
browser or gem version. Bring that across even if the file itself stays out. One
project skipped `spec/support/capybara.rb` this way for several upgrades, and
missed a workaround without which every browser spec failed on Chrome 158.

**Reinstating a deleted skill is not just copying it back.**
`references/reinstating-a-skill.md` has the four changes it needs. Two of
them, checking what a `SKILL.md`'s description claims the project has and what
its body claims its reference files cover, apply to any `SKILL.md` that arrives
whole.

**Check every claim against the code before writing it down** (§ "The rule
that matters most"). Adapting from memory of what the template said is exactly
how a flat-but-wrong statement gets in.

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
exactly what reporting a bug upstream and fixing it here in the meantime
leads to — leaves those
hunks inside the range diff, where they reverse-match, conflict, or worst of all
apply a second time somewhere the context happens to fit.

Two signs that some commits already landed: a commit in *this* project's log
naming an upstream change (`git log --oneline --grep=<topic>`), and an issue
this project filed upstream that has since been closed (Step 0).

When the range is whole, one patch is right (leave Step 1b's skipped files out
of `<paths>`):

```bash
git diff --no-renames <sync-point>..<target> -- <paths> > "$SCRATCH/x.patch"
patch -p1 --no-backup-if-mismatch --batch --forward < "$SCRATCH/x.patch"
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
git log --oneline <sync-point>..<target> -- "$f"   # oldest last; read upward
for c in <the commits you want, oldest first>; do
  git show --no-renames "$c" -- "$f" > "$SCRATCH/p.patch"
  [ -s "$SCRATCH/p.patch" ] && patch -p1 --batch --forward --no-backup-if-mismatch < "$SCRATCH/p.patch"
done
```

A commit that touched a same-named file in a different directory produces an
empty patch, which the `-s` test skips — worth knowing, because `rails-stack`
and `rails-authentication` both carry a `references/configuration.md`.

`--no-renames` because macOS's `patch` can't apply git's rename headers; a
renamed file arrives as a deletion plus an addition. `--batch` keeps `patch`
from stopping for input on a mismatch. `--forward` keeps
it from undoing work already here. Without it, a file that already has the
patch's first hunk looks like a reversed patch, and `patch --batch` takes that
hunk back out and rejects the rest. With it, `patch` prints "Ignoring previously
applied (or reversed) patch", leaves the file as it was, and puts **every** hunk
for that file in its `.rej`, including the ones not yet applied. So that message
means part of the range is already in the file: read the `.rej` and apply
the missing hunks by hand, or go commit by commit as above. (Checked 2026-11-26
with macOS's `patch 2.0-12u11-Apple`.)

**Read each `.rej` before treating it as a failure.** A hunk often rejects
because an earlier session already rewrote that passage — the hunk's *content*
can still be wanted even though its context is gone. Decide whether what it adds
applies here, and add it by hand if so.

**Ask what a rejected hunk is an edit *to*.** There is a second cause, at least
as common on a first upgrade, and it points somewhere completely different: a
hunk *in range* can be an edit to content added *below* the sync point that this
fork never absorbed. The context it expects has never existed here, so it
rejects — and hand-applying it would produce edits to a section that is not
there. The thing to go find is the missing material, not a home for the hunk.

The tell is in the hunk header. `@@ -151,12 +308,81 @@` says upstream's file had
grown to 308 lines at that point; if this project's copy is nowhere near that,
the hunk is editing material the fork does not have. Before deciding what to
apply, run the gap check from Step 0 — the Step 1 classification over
`<starting commit>..<sync-point>` — for that one file.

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

## Code in skills is a change to code

A hunk inside a code block in a skill changes code, not prose: a listing that
copies a file (its first line is a comment naming the file), or a snippet of
one. Don't patch it in as text. Read it as a proposed change to the file it
describes and settle it by § "The rule that matters most": the file already
matches, the file should change (code and spec first, then the text), or the
file differs on purpose (describe what it does, record the difference).

Then, in a launched project, point at the file rather than copying it. The
template's skills carry listings because they are recipes for files a new
project hasn't written yet. Once the file exists, the file is the record and a
copy in a skill only drifts from it. Keep the reasoning around the listing and
replace the code with a pointer: "`config/initializers/job_argument_logging.rb`
is the lasting copy". A later upstream hunk to a listing replaced this way
rejects; read that `.rej` the same way, as a proposed change to the file.

`bin/check-skills` compares every listing with the file it names and warns
about lines the file doesn't contain. Each warning needs one of those answers.

## Build and maintain this project's adaptation table

Upstream is a template that presents decisions as open. A project built from it has
already made most of those decisions. On the first upgrade, create a table
that records the project's settled choices so future upgrades do not have to
re-derive them.

The table lives in `.forty-dollar-rails.json` under `adaptations`: one key
per upstream assumption, and this project's answer as the value. Start from
these keys:

| Upstream assumes | This project |
|---|---|
| Postgres 18 with pgvector | |
| Mail via Resend | |
| Solid Queue / Solid Cache / Solid Cable on the primary DB | |
| Storage is Cloudflare R2, image processor is vips | |
| Sentry and BetterStack are optional | |

Fill in the right column by reading `CLAUDE.md`, `Gemfile`, `config/`, and the
skills actually present in `.claude/skills/`. If the project uses the upstream
default for a row, say so explicitly (e.g., "same as upstream"), so it is clear
the row was considered rather than skipped.

On later upgrades, read the table first. If a newly arrived upstream hunk
assumes one of the left-column defaults, check the table before deciding whether
to apply, adapt, or skip it. Update the table when the project's choices change.

If a decision does not match any row, add a new key. If the project later
reverses a decision, update the value and add a `decisions` entry saying when
it changed.

## Hunks that are template-only by definition

Reject these without agonising. They are all upstream being a template:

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
`ci.yml`'s deploy `if:` ends with `github.repository != 'jamiemccarthy/forty-dollar-rails'`.
It exists so the template's own CI can pass, and it is always true in a project
built from it,
so this project still deploys as before. Taking it keeps `ci.yml` in step with
upstream and the next upgrade's diff smaller.

**Upgrade notes are read, not copied.** `bin/upgrade-notes` reads
`docs/upgrading/YYYY-MM-DD-*.md` from upstream; leave them out of this
project. § "Start from upstream's copy of this skill" brings in the rest of
that directory, and both scripts, whole.

**`.opencode/` is not on this list either — take it,** with every change to
the secret guard, in both editors' copies, and run both test suites:
`references/secret-guard.md`.

## `Gemfile.lock`: never copy it, read it for gem updates

This project's `Gemfile.lock` records its own gems, so don't copy upstream's or
patch it. But a version upstream raised can be a fix this project needs too. List
what moved, and the commits that say why:

```bash
git diff <sync-point>..<target> -- Gemfile.lock
git log --format='%h %s%n%b' <sync-point>..<target> -- Gemfile.lock
```

For each gem this project also has, at a lower version, update it here with
`bundle update <gem> --conservative`. Put security fixes, and updates that have to
land before another gem's, first. The `rails-stack` skill's `references/gems.md`
covers the publish cooldown and what to check after a major version change.

## Not every section applies to a forked project

A fork that diverged months ago has already made decisions the template still
presents as open. Before applying a section, ask whether it references
infrastructure the project doesn't have (cable monitoring is opt-in), a pattern
the project already follows (note the existing code rather than restating), a
build instruction for something already built (a `rails generate` phase is past
tense here), or a tool-specific workflow (`AskUserQuestion` is a Claude Code
tool — say "ask the user" instead). Skip or adapt accordingly, and record the
decision under `decisions`.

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

A new script that wants a credential, a setting that wants a DNS record or a
GitHub secret, a service this project has never used: you can create none of
those, and nothing announces them, because they arrive as ordinary hunks,
usually in docs. `references/user-only-changes.md` has where to look, how to
sort each into "doesn't apply", "you can do it" and "only the user can", what
a request the user can act on contains, and why a tool that quietly does less
without its credential is the one to watch for. Collect them and ask once;
record every answer under `decisions`, the noes included.

## Reconcile CLAUDE.md and the skills index

### Check pointers into CLAUDE.md

Skills routinely point at CLAUDE.md — "recorded in CLAUDE.md § Project
environment", "document it under Infrastructure State". Those pointers rot in
both directions: this project's CLAUDE.md gets reorganised, and upstream writes
new ones against *its* CLAUDE.md, which is laid out differently. Nothing checks
them, and a wrong pointer sends a reader to a section that does not exist.

```bash
grep -rn 'CLAUDE\.md' .claude/skills/ | grep -vE 'forty-dollar-upgrade'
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

Diff the two lists on every upgrade. The project's own CLAUDE.md is
authoritative for what this project has; upstream's CLAUDE.md
(`git show <target>:CLAUDE.md`) shows the upstream shape and may suggest newly added skills that should be adopted here.
If the project deleted a skill on purpose, the row should also be gone or
annotated.

## Report what belongs upstream as an issue

A bug or learning that any project built from the template would benefit
from goes upstream as a GitHub issue; never change upstream directly. The
issue is public and stays indexed, so draft it in the conversation, strip
everything that belongs to this project, show the user the exact text, and
file only once they approve it. `references/reporting-upstream.md` has the
steps and the list of what to strip.

## Step 5 — verify by running what just arrived

Run these at the end of every round, and after each chunk of a large one:

```bash
bin/check-skills                                      # no errors; answer every warning in the round's log
bin/check-skills --new-since <commit before the round>
bin/upgrade-notes <sync-point> <target>               # nothing TO DO unless declined and recorded
bundle exec rake rspec:claude                         # whenever code changed
```

The spec suite checks code only, and most of an upgrade is text. A suite that
stays green after every commit says nothing about the skills: one round ran it
six times, green each time, while it broke the layout of four skill files and
wrote three statements about code the project didn't have.

Not an afterthought and not the user's job. New scripts are the cheapest check
in the round and they find things no amount of reading the diff would. On one
upgrade these commands turned up four separate problems: a newly arrived script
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

## Finish by updating the record

- **`.forty-dollar-rails.json`:** set `synced_to` to `<target>` and today's
  date, and update `options`, `adaptations` and `decisions` with anything this
  round changed or asked. A note the project declined goes under `decisions`
  with its name in `"note"`, so `bin/upgrade-notes` stops listing it. Check it still parses:
  `ruby -rjson -e 'JSON.parse(File.read(".forty-dollar-rails.json"))'`.
- **The commit message** carries the round's log (§ "The upgrade's record"):
  what was applied, what was rejected and why, the table of passages about code
  with each outcome (§ "The rule that matters most"), the ledger's skipped
  rows, and every decision that went to the user **with the user's answer**,
  including the noes. It is the fastest way
  for the next round to see what has already been argued out.
- **Anything that belongs upstream:** offer to report it
  (§ "Report what belongs upstream as an issue").
