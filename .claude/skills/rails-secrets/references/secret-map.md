# Where each credential lives

One section per location: what is kept there, how it got there, how to inspect
it without printing a value, and what belongs somewhere else.

---

## `.env` — development only

Gitignored by the `/.env*` rule, with `!/.env.example` negating it for the
template. Plaintext. Loaded by `dotenv-rails` in development **and
test**, which matters more than it sounds — a spec can exercise a blank value
from `.env` exactly as development would.

`.env.example` is the authoritative list of what belongs here; read it rather
than any prose summary, since every project adds to it. In this project that is
the Sentry DSN, the R2 credentials and bucket, the Brevo SMTP pair, the auth and
Active Record encryption keys, the Empire gateway settings, and `HCLOUD_TOKEN`
for `bin/check-origin-firewall`.

Two deliberate choices in that file worth knowing before you "fix" them, both of
which forty-dollar-rails ships and explains in comments:

- **No `DATABASE_URL`.** Setting one would clobber `RAILS_ENV=test`, so
  `config/database.yml` handles development and test instead.
- **No `AWS_REGION` or `AWS_ENDPOINT`.** `config/storage.yml` hardcodes
  `region: auto`, because the AWS SDK validates the region before honouring an
  endpoint — an unset `AWS_REGION` raises `MissingRegionError` at boot rather
  than falling back. It builds the endpoint from `CLOUDFLARE_ACCOUNT_ID`. (This
  project's buckets have no data-residency jurisdiction, so it does not read the
  `CLOUDFLARE_R2_JURISDICTION` that forty-dollar-rails supports.)

**The R2 credentials here are the development token's.** The laptop never holds
the production pair. If you find yourself pasting a production value into
`.env`, that is the mistake, not a shortcut.

Inspect without printing:

```bash
bin/secrets names              # which names are set
bin/secrets check SENTRY_DSN   # absent / empty / set (N chars)
bin/secrets lint               # empty values, duplicates, malformed lines, CRLF
```

### The blank-value trap

`.env.example` ships names with empty values, and `cp .env.example .env`
materialises them as **empty strings, not missing keys**. So
`ENV.fetch("MAIL_FROM") { "fallback" }` returns `""` and the fallback never
runs. For any variable with a meaningful default, write:

```ruby
ENV["MAIL_FROM"].presence || "App <noreply@mail.example.com>"
```

This is why `bin/secrets check` distinguishes "absent" from "present but
empty" — they behave differently and only one of them is visible to
`ENV.fetch`.

---

## The two Kamal secrets files

Kamal reads two files, not one, and merges them (`Kamal::Secrets#secrets_filenames`,
checked against 2.12.0 on 2026-08-30). The `-common` file is loaded whether or
not the project uses deploy destinations. The second file wins on any name it
defines:

| File | In git | Contents | Exists on |
|---|---|---|---|
| `.kamal/secrets-common` | Yes | one `NAME=$NAME` line per secret — no values | laptop and CI |
| `.kamal/secrets` | No (`/.kamal/secrets`) | real production values | laptop only |

`NAME=$NAME` tells Kamal to read that name from the environment. So the same
committed file produces both behaviours:

- **On the laptop**, `.kamal/secrets` exists and overrides every indirection, so
  the environment is never consulted. `cd` into the project and run
  `kamal console` or `kamal app logs`; there is nothing to set first, and
  switching projects is just another `cd`.
- **In a CI runner**, only the committed file exists, so each name falls through
  to the matching GitHub `production` environment secret, which the deploy job's
  `env:` block puts in the environment. No plaintext file is ever written.

Kamal requires every name listed under `env: secret:` in `config/deploy.yml` to
appear in one of the two files. A missing *name* is a hard error before anything
deploys:

```
Kamal::ConfigurationError: Secret 'DATABASE_URL' not found in .kamal/secrets-common
```

A missing *value* is not. An unset environment variable resolves to an empty
string, which passes every structural check and fails at runtime instead:

```bash
bin/secrets names .kamal/secrets              # names present
bin/secrets check BREVO_SMTP_KEY .kamal/secrets   # is there actually a value
```

"Name present" and "value present" are different questions. Ask the second.
That is also why the deploy job in `ci.yml` checks each variable is non-empty
before calling `kamal deploy`.

`.kamal/secrets-common` is safe to read and to commit by construction — it holds
no values — so the hook that blocks printing secrets files deliberately allows it.

---

## Rails encrypted credentials

`config/credentials.yml.enc` would be committed and encrypted; `config/master.key`
decrypts it and is gitignored by the `/config/*.key` rule.

**A fresh project built from forty-dollar-rails encrypts nothing.** Its only
`Rails.application.credentials` occurrences are inside commented-out generator
defaults in `config/storage.yml` and `config/environments/production.rb`,
secrets travel as environment variables instead, and `RAILS_MASTER_KEY` is
commented out in both test jobs.

Whether that is still true of a given project takes two commands:

```bash
grep -rn "Rails.application.credentials\|credentials\.dig" app lib config | grep -v '^\s*#'
ls config/credentials.yml.enc config/credentials/ 2>/dev/null
```

Hits in the first, or files in the second, mean the project has started
encrypting things and the rest of this section applies to it.

That change happens the first time anything real goes into credentials — typically
Active Record encryption keys, which `encrypts` needs configured before the
class loads. At that point a Rails boot decrypts credentials in **every**
environment, not just production, because Active Record's railtie reads those
keys during initialization. A test job then needs a key, and the question of
*which* key becomes important.

The answer is per-environment credentials, worked out and checked end to end
in `rails-stack`'s `references/configuration.md` § Secrets, which carries the
commands as well as the reasoning. Read that before adding anything to
credentials. The short
version: give test its own `config/credentials/test.yml.enc` holding only
dummy values, and commit `config/credentials/test.key` — it decrypts nothing
worth having, so CI needs no repository secret and contributors need nothing
distributed to them.

Two traps that come with it:

- **The env var name does not vary by environment.** `RAILS_MASTER_KEY` is
  hardcoded whatever the environment, and the env var beats the key file. Set
  it anywhere — a CI job, a stray `.env` line, an exported shell variable —
  and it will be applied to `test.yml.enc` and break decryption.
- **The fallback is per file, not per key.** A credential in
  `credentials.yml.enc` but missing from `test.yml.enc` reads as `nil` rather
  than falling through. Anything read during boot must exist in both.

---

## GitHub secrets

Covered in `github-secrets.md` — the two tiers, what GitHub will and will not
tell you about them, and how to check from the laptop.

---

## A running CI job's environment

No protection whatsoever. Every secret mapped into a job's `env:` block is
readable by every process the job runs, `bundle install` included.

This is the location that makes placement matter, and it is the subject of
`threat-model.md`. The short form: the deploy job holds the full production set
— including one credential that is root on the VM — and it is the only job that
should ever hold them.

---

## The container on the VM

Kamal passes through only the names listed under `env: secret:` in
`config/deploy.yml`. A name declared in a secrets file but missing from that
list never reaches the app — a real failure mode, since the lists are
maintained by hand in three files (`config/deploy.yml`, `.kamal/secrets-common`,
and the deploy job's `env:` block in `ci.yml`).

Confirm a value arrived without printing it, by asking for its length:

```bash
bundle exec kamal app exec --reuse -- sh -c 'printenv VAR_NAME | wc -c'
```

`0` means missing or empty. Never `printenv | grep VAR_NAME` — that puts the
live value in the transcript, and rotation becomes the only remedy.

`--reuse` matters for a second reason: without it Kamal starts a new container
and logs into the registry on the host first, leaving a durable token in
`/root/.docker/config.json`. See `deploy-and-verify/references/secrets-in-production.md` § "Identifying
which registry credential the VM is holding".
