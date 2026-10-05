# After changing a stack choice

Dropping a service, switching mail providers, moving off Postgres 18 — the
code half of a change like that announces itself, because something breaks or
a grep comes back empty. The instructions do not. Skills, `CLAUDE.md` and
`README.md` go on describing the old choice as fact, and later sessions read
them as fact. So once the change lands, spend a few minutes on the prose:

```bash
git grep -nEi "Sentry" -- '.claude/skills' 'CLAUDE.md' 'README.md' 'docs' \
  ':!docs/PROJECT_ADR.md'
```

`docs/PROJECT_ADR.md` is excluded because naming an option the project
rejected is exactly what that file is for.

A hit is not itself a problem — a sentence may be conditioning correctly, or
naming the thing as the road not taken. Ask one question of each: **does this
sentence assert the thing, or condition on it?** Then one of four fixes:
delete it, swap in the new choice, add the "if", or leave it alone.

Adding the "if" is usually the better repair, and not only for tidiness. A
conditional sentence stays correct the next time the answer changes, and it
tells the reader that an answer exists to be looked up — `CLAUDE.md`'s
`## Stack` and `## Third-Party Services` sections are where to look it up.

