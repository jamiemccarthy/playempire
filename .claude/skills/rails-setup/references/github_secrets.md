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

**The value must never pass through the chat.**

`gh secret set` takes the value in exactly three ways, and no others:
`--body <value>`, `--env-file <dotenv file>`, or **standard input when
neither flag is given**. There is no `--body-file`. Pick by where the
value already lives.

**Already in a file on disk** — `RAILS_MASTER_KEY` is the only one.
Redirect the file into the command so the value is never in a variable,
a command line, or the transcript:

```bash
gh secret set RAILS_MASTER_KEY --env production < config/master.key
```

Confirm the length first with `wc -c config/master.key` — it should be
32. (`gh` strips trailing newlines from standard input, so a file that
ends in one still sets the right value.)

**Only in the user's password manager** — everything else. Ask the
user to run the command themselves; give them the line to paste:

```bash
gh secret set RESEND_API_KEY --env production
```

With no `--body` and nothing piped in, `gh` prompts for the value on a
hidden input, so nothing lands in shell history or the transcript. The
prompt needs a terminal, so the user runs this in their own shell — not
Claude. This is the default for every real secret.

**Already exported in the user's shell** — pass the variable, which the
shell expands at execution; only the command *text* is recorded:

```bash
gh secret set RAILS_MASTER_KEY --body "$RAILS_MASTER_KEY" --env production
```

For multi-line values or anything shell-fragile, pipe instead. Omit
`--body` entirely — that is what makes `gh` read standard input:

```bash
printf '%s' "$VAL" | gh secret set NAME --env production
```

**Never write `--body -`.** It does not mean "read from standard
input"; it sets the secret to the literal one-character string `-`,
and the pipe feeding it is discarded. Nothing fails at that moment —
the breakage surfaces later and elsewhere, as `key must be 16 bytes`
from Rails or `denied: denied` at docker login.

**How much exposure does `gh` actually cost?** Less than the
alternative Claude might otherwise reach for. Shell expansion happens
at execution, so a `--body "$VAR"` command records the variable name,
not the value; a user pasting the literal value into a command records
the value. The zero-exposure option is the GitHub web UI — Settings →
Secrets and variables → Actions → Environments → production. Offer it
whenever the user asks, and prefer it for anything they would rather
not have in a shell at all.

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
needed scope). The laptop-side classic PAT — the one that pushes the
first image during `kamal setup` and pulls on a laptop deploy — lives
in `.kamal/secrets`, not GHA secrets. See `services_signup.md`
§ ghcr.io.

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

## Test jobs and credentials

`ci.yml` ships with `RAILS_MASTER_KEY` commented out in the `env:` blocks of
both the `test` and `system-test` jobs, and rails-base has no
`config/credentials.yml.enc` at all. So a fresh fork encrypts nothing and the
test jobs need no key. This section is about the moment that changes — the
first time you put a value in credentials, typically
`active_record_encryption` keys.

At that point a Rails boot decrypts credentials in **every** environment, not
just production: Active Record's railtie reads the encryption keys during
initialization (`active_record/railtie.rb:364`). That is why the failure lands
on `environment` before a single spec runs, and why it reads like a database
problem — it surfaces under `db:test:prepare`, and RuboCop still passes
because it never boots the app.

**Give the test environment its own credentials rather than sharing the
production key.** Rails resolves credentials per environment
(`rails/application/configuration.rb:643`): if
`config/credentials/test.yml.enc` exists it is used, otherwise the shared
`config/credentials.yml.enc` is. Production is unaffected, because no
`production.yml.enc` exists and it keeps falling back.

```bash
bin/rails credentials:edit --environment test
```

Put only dummy values in it — the encryption keys the boot path reads, and
nothing else. Rails agrees with this: it deliberately skips generating a
`secret_key_base` for test and development credentials
(`rails/commands/credentials/credentials_command.rb:111`).

Then commit the key. `credentials:edit` appends `/config/credentials/*.key`
to `.gitignore`, and rails-base **already** carries that rule further up the
file, so you have to remove or negate **both** — check for two copies, since
the generator does not notice the existing one.

```
!/config/credentials/test.key
```

A committed test key is the point of the exercise: CI then needs no
repository-level secret, contributors need nothing distributed to them to run
specs, and the only GitHub secrets left are the environment-scoped production
set. If a real value ever seems to belong in test credentials, that is the
signal to reconsider — not to un-commit the key.

**Leave `RAILS_MASTER_KEY` commented out in `ci.yml`.** The env var name does
not vary by environment — `Rails.application.encrypted` hard-codes
`env_key: "RAILS_MASTER_KEY"` (`rails/application.rb:516`) — so setting it in
a test job would override the test key file and break decryption. There is
nothing to uncomment and no repository secret to create.

### The cost, stated plainly

Two credentials files to maintain. The fallback is **per file, not per key**:
a key present in `credentials.yml.enc` but missing from `test.yml.enc` does
not fall through, it reads as `nil` and raises the first time something asks
for it (`active_record/encryption/config.rb:44`). Every credential read during
boot has to exist in both files, and adding one later means remembering the
dummy. That is the trade — do this when you first put something in
credentials, not before.

### Verified

Rails 8.1.3.1, run end to end in rails-base: with `config/credentials/test.key`
present and `config/master.key` moved out of the tree entirely, a
`RAILS_ENV=test` boot read `test.yml.enc` and the suite passed. A
`RAILS_ENV=production` boot in the same state still resolved to
`config/credentials.yml.enc` and `config/master.key`.

This skill is deleted after launch. The standing version of this arrangement —
the two secret tiers, why CI holds no production key, and the two traps that
come with per-environment credentials — lives in `rails-stack`'s
`references/configuration.md` § Secrets.

## Branch protection (optional)

As of 2026-04 GitHub requires Team/Enterprise for branch protection on
private repos. If available:

- Repo → Settings → Branches → Add rule for `main`
- Require status checks: `scan_ruby`, `lint`, `test`, `system-test`
- Require branches up-to-date before merging
- Don't allow bypass
