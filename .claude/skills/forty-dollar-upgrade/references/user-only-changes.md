# Upstream changes that need something only the user can provide

Read when a hunk mentions a credential, an environment variable, a GitHub
secret, a DNS record, or a service this project has never used.

## When an upstream change needs something only the user can provide

Some upstream changes are not finished when the files are in place. A new
script wants a credential that does not exist yet. A new setting wants a DNS
record, a GitHub secret, or an account with a service this project has never
used. You cannot create any of those, and the upgrade is not done until the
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
git diff <sync-point>..<target> -- \
  .env.example config/deploy.yml .github/workflows/ Gemfile
```

`bin/secrets diff` is the sharpest of these, because it compares what the
project *has* against what the template says it should have. Read a name that
appears only in `.env.example` as a question to answer, not as drift to ignore.

### Then decide which of three things it is

Do this before writing anything to the user:

1. **Does not apply here.** The upstream change assumes a service or an
   arrangement this project does not use. Record the reason under `decisions`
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
first one leaves the rest of the upgrade unapplied while the user answers a
question about a Hetzner token. (On a large range, `SKILL.md` § "On a large range, list
everything before applying anything" moves this to the front instead — the
questions are still batched, just batched before the work.)

Write down the decision **either way**. A "no" is a project decision, not an
absence of one, and if it lives only in the conversation the next round
rediscovers the same gap and asks again. `decisions` in
`.forty-dollar-rails.json` is the minimum; if the
answer is durable — "this project will not use X" — it belongs in CLAUDE.md
where the next session reads it without being told to look.
