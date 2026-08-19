# GitHub Actions secrets

The CI workflow shipped in rails-base is `.github/workflows/ci.yml`
with the `deploy` job already carrying `environment: production` so it
can read environment-scoped secrets. Verify with `grep "environment:
production" .github/workflows/ci.yml` — if missing for any reason, add
the line under the `deploy:` job (before `if:`). Without it,
environment-scoped secrets won't be visible to the deploy step.

Add these in **Settings → Secrets and variables → Actions →
Environments → production**, or via the `gh` CLI (see § Provisioning
via `gh secret set` below).

## Provisioning via `gh secret set`

**The value must never pass through the chat.** Which form to use
depends on where the value already lives.

**Already in a file on disk** — `RAILS_MASTER_KEY` is the only one:

```bash
gh secret set RAILS_MASTER_KEY --body-file config/master.key --env production
```

`config/master.key` has no trailing newline, so this transfers the key
byte-for-byte without anyone reading it. Confirm the length first with
`wc -c config/master.key` — it should be 32.

**Only in the user's password manager** — everything else. Ask the
user to run the command themselves, giving them the line to paste with
a placeholder where the value goes:

```bash
gh secret set RESEND_API_KEY --env production
```

With no `-b` / `--body-file`, `gh` prompts for the value on a hidden
input, so nothing lands in shell history or the transcript. The prompt
needs a terminal, so the user runs this in their own shell — not
Claude. This is the default for every real secret.

**Already exported in the user's shell** — the body-arg form works,
and the value is never printed:

```bash
gh secret set RAILS_MASTER_KEY -b "$RAILS_MASTER_KEY" --env production
```

For multi-line values or anything shell-fragile, use `printf` (no
trailing newline) into `--body-file -`:

```bash
printf '%s' "$VAL" | gh secret set NAME --body-file - --env production
```

**Don't use `echo ... | gh secret set --body -`** — that combo has
silently corrupted secret values in practice (downstream failures
like `key must be 16 bytes` and `denied: denied` at docker login).

**Verify by name, not by value.** GitHub never returns a secret's
value, so `gh secret list --env production` is the check: it shows
which names exist and when each was last updated.

## ghcr.io push from GHA — no secret needed

The shipped `ci.yml` declares `permissions: packages: write` on the
deploy job and feeds the built-in `${{ secrets.GITHUB_TOKEN }}` into
Kamal's `KAMAL_REGISTRY_PASSWORD` env var. **There is no
`KAMAL_REGISTRY_PASSWORD` secret to add to GHA** — older versions of
this skill instructed creating a fine-grained PAT for this; that was
both wrong (fine-grained PATs don't work for ghcr.io at all, only
classic PATs do) and unnecessary (GITHUB_TOKEN already has the
needed scope). The laptop-side classic PAT for `kamal app exec`
etc. lives in `.kamal/secrets`, not GHA secrets — see
`services_signup.md` § ghcr.io.

## Required for the deploy job to work at all

1. **`RAILS_MASTER_KEY`** — contents of `config/master.key` (one line, no
   trailing newline).
2. **`SSH_PRIVATE_KEY`** — the private key matching
   `id_<MYAPP>_production_deploy` that's installed in the VM's
   `authorized_keys`.
3. **`DATABASE_URL`** — Neon production pooled connection string.
4. **`DATABASE_URL_NEON_UNPOOLED`** — Neon direct/unpooled connection
   string. Used by `bin/docker-entrypoint` for `db:prepare` at boot;
   bypasses PgBouncer to keep advisory locks session-stable (otherwise
   migrations can fail with `ActiveRecord::ConcurrentMigrationError`).

## Required for the running app to function

5. **`SENTRY_DSN`** — Sentry project DSN.
6. **Email provider secret (per D2.2)** — either:
   - **`RESEND_API_KEY`** — Resend API key (if D2.2 = Resend), or
   - **`BREVO_SMTP_KEY`** — Brevo SMTP password (if D2.2 = Brevo).
   The Brevo branch also carries a non-secret `BREVO_SMTP_LOGIN`
   value (the synthetic `<id>@smtp-brevo.com` from D2.2) — set as a
   GHA **variable** rather than secret, or hardcode the literal value
   into `production.rb`. Skip both entirely if D2.1 included "Skip
   transactional email."
7. **`AWS_ACCESS_KEY_ID`** — Cloudflare R2 token access key.
8. **`AWS_SECRET_ACCESS_KEY`** — Cloudflare R2 token secret.
9. **`CLOUDFLARE_ACCOUNT_ID`** — Cloudflare account ID (for the R2
   endpoint URL).

## Optional — for projects using the ai-features skill

The shipped `ci.yml` references two more secrets that AI-Gateway-using
projects need. Leave them blank in GHA (and remove the corresponding
lines from `ci.yml`'s deploy step) if the project isn't wiring up
Anthropic / Cloudflare AI Gateway:

10. **`CLOUDFLARE_GATEWAY_ID`** — the AI Gateway ID (not the account
    ID — those are different). See the `ai-features` skill for
    creation.
11. **`ANTHROPIC_API_KEY`** — Anthropic API key. Only used when **not**
    using BYOK; with BYOK the key lives in Cloudflare and Rails sends
    a blank `x-api-key` header. See `ai-features` § BYOK setup.

## Optional — for BetterStack OpenTelemetry tracing

If using the Rails OTel integration (see `betterstack_otel.md`):

12. **`BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN`** — token from the
    OpenTelemetry source you created in BetterStack. Also referenced in
    `deploy.yml` `env: secret`. The ingesting-host hostname goes in
    `env: clear`, not as a secret.

The deploy job in `ci.yml` writes a `.kamal/secrets` file at runtime
from these env vars before invoking `kamal deploy`. If you add new
secrets to `env: secret` in `config/deploy.yml` later, you have to add
them in three places:

1. `config/deploy.yml` `env: secret:` list
2. The deploy job's `env:` block in `ci.yml` (mapping `${{ secrets.X }}` → `X`)
3. The heredoc that writes `.kamal/secrets` in the deploy job

Miss any one and the deploy fails opaquely.

## Test jobs need RAILS_MASTER_KEY too (once credentials are used)

`ci.yml` ships with `RAILS_MASTER_KEY` commented out in the `env:` blocks
of both the `test` and `system-test` jobs. That's fine while the app has
nothing in `config/credentials.yml.enc`. The moment you add anything —
e.g. `active_record_encryption` keys — those jobs fail with:

```
ActiveRecord::Encryption::Errors::Configuration:
  Missing Active Record encryption credential: active_record_encryption.primary_key
```

Fix, two steps:

1. Uncomment `RAILS_MASTER_KEY: ${{ secrets.RAILS_MASTER_KEY }}` in the
   `env:` block of both the `test` and `system-test` jobs, then push (the
   workflow change must land on a commit before it takes effect — re-running
   an old job replays the old workflow).
2. Add `RAILS_MASTER_KEY` as a **repository** secret (Settings → Secrets and
   variables → Actions → **Repository secrets**), with the same value as the
   `production`-environment secret. The `test` and `system-test` jobs have no
   `environment:` declaration, so the environment-scoped secret reads back
   blank in them even when uncommented — only the `deploy` job (which declares
   `environment: production`) can see it. `gh secret list` and the UI will
   show the environment secret exists, but its value is empty in a job without
   a matching `environment:`.

## Branch protection (optional)

As of 2026-04 GitHub requires Team/Enterprise for branch protection on
private repos. If available:

- Repo → Settings → Branches → Add rule for `main`
- Require status checks: `scan_ruby`, `lint`, `test`, `system-test`
- Require branches up-to-date before merging
- Don't allow bypass
