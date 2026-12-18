# Inferring the sync point

Read when `.forty-dollar-rails.json` is missing or has no `synced_to`. The
sync point is the last upstream commit this project absorbed.

If the file is missing, the sync point has to be inferred. Try these in order.

**Earlier upgrade commits.** Each one names the range it applied in its
subject:

```bash
git log --grep='^forty-dollar-upgrade:' --format='%h %ad %s' --date=short -5
```

**The commit the project was made from.** "Use this template" creates a first
commit whose files are exactly those of the upstream commit it was made from,
so the two share a tree:

```bash
root=$(git rev-list --max-parents=0 HEAD | tail -1)
git log --format='%H %T %ad %s' --date=short forty-dollar-rails/main \
  | grep " $(git rev-parse "$root^{tree}") "
```

A match is the sync point for a project that has never been upgraded, and only
a lower bound for one that has been upgraded by hand.

Do **not** try to infer it by asking which upstream commit this project's files
match byte for byte. A project edits nearly every shared file within its first
few months, after which only a handful match at any commit in the history — a
flat count with no peak to read. Two cheaper methods survive that drift:

**Marker files.** List the files each upstream commit *added*, then check
whether this project has them. A file that is absent here puts the sync point
below the commit that added it; the oldest such commit bounds it.

```bash
git log --oneline --diff-filter=A --name-only -30 forty-dollar-rails/main
```

**Commit subjects and dates.** A project absorbing upstream work usually reuses
the subject line, so the two logs read side by side line up.

```bash
git log --format='%h %ad %s' --date=short -40 HEAD
git log --format='%h %ad %s' --date=short -40 forty-dollar-rails/main
```

The newest upstream subject that also appears in this project's log, on or near
the same date, is the sync point. If none of these is conclusive, ask the user
before proceeding.

Byte-identity still does real work in Step 1 below, where the question is "did
*this file* change here", not "when did we last sync".
