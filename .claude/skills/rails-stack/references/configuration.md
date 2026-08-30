# Configuration facts that bite

Settings in this app that are non-obvious, load-bearing, or both. Each one has
cost someone a debugging session. They stay true for the life of the project —
this is the "why is it like that" reference, not a setup checklist.

Read before changing anything in `config/`, the `Dockerfile`, or the Kamal
deploy configuration.

## Active Storage and R2

**`region: auto` is hardcoded in `config/storage.yml`, not read from an env
var.** The AWS SDK validates the region *before* it honors a custom
`endpoint`, so an empty `AWS_REGION` raises `MissingRegionError` at boot
rather than at first upload.

**`force_path_style: true` is required for R2.** Without it the SDK builds
virtual-host-style bucket URLs that R2 doesn't serve.

For building asset URLs, see the `r2-upload` skill — the short version is that
`ActiveStorage.asset_host` isn't a real reader and you want
`Rails.application.config.active_storage.asset_host`.

## Assets and the Docker build

**The `.gitignore` entry for built assets must be the glob form**,
`/app/assets/builds/*`. Without the trailing `/*`, the `!.keep` exception below
it is inert, the directory doesn't exist in a fresh clone, and the Docker build
fails somewhere much less obvious.

**The stylesheet entry point is `application.scss`**, not `.css`. dartsass
compiles from the `.scss`; a `.css` file of the same name silently wins in
Propshaft's load path and your styles stop updating.

**`assets:precompile` in the Dockerfile runs under a row of dummy env vars, and
the list grows as you add gems.** Precompilation boots Rails in production
mode, which eager-loads the whole app — every initializer, and
`config/storage.yml`. Any gem that validates its configuration at boot fails
here, even though the build has no real credentials: the master key is
deliberately not a build argument, and everything else is resolved through
`.kamal/secrets-common` and only exists at runtime.

The current set is `DATABASE_URL`, `SECRET_KEY_BASE_DUMMY`, `AWS_BUCKET`,
`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and `CLOUDFLARE_ACCOUNT_ID`, with
`dartsass:build` named explicitly ahead of `assets:precompile` so a Sass error
fails the build loudly instead of yielding a missing stylesheet at runtime. The
`rails-setup` skill's `references/dockerfile_patches.md` explains what each one
prevents, while that skill is still present — it is deleted after launch, and
the rule below is the part that has to survive it.

**The rule to carry forward:** a new gem that reads an env var at boot needs a
dummy value added here, or the next image build breaks — usually with an error
from deep inside the gem that doesn't mention Docker. The
`AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` pair is the instructive case: it
isn't there for correctness but for speed, because `aws-sdk-s3` otherwise falls
back to EC2 instance-metadata lookup and spends 60+ seconds timing out.

`SECRET_KEY_BASE_DUMMY` has a second consequence: **any initializer that reads
`Rails.application.credentials` must guard on
`ENV["SECRET_KEY_BASE_DUMMY"].blank?`**, or it raises during the image build.

## Background jobs

**`SOLID_QUEUE_IN_PUMA: true` must be in Kamal's `env.clear`.** `config/puma.rb`
gates `plugin :solid_queue` on that variable. Without it jobs enqueue normally
and never run — no error, just a queue that grows.

**Solid Queue's and Solid Cache's `connects_to :primary` belongs in
`config/application.rb`, never in `config/environments/*.rb`.** Environment
files load *after* application.rb and re-override the setting, which is
confusing precisely because putting it there looks more correct.

## HTTPS, hosts, and the health check

**`config.assume_ssl = true` is required behind Cloudflare.** Cloudflare
terminates TLS and forwards plain HTTP; without this, `force_ssl` sees an
insecure request and redirects forever.

**`/up` must be excluded from both `force_ssl` and `host_authorization`.**
Kamal's health check sends no `Host` header and speaks plain HTTP. Excluding it
from only one of the two produces a container that deploys, passes locally, and
fails health checks in production.

**`config.hosts` needs the regex form for subdomains**:
`/.*\.yourdomain\.com/`. The string form matches one exact host.

## Cloudflare and the firewall

**Cloudflare SSL mode must be Full (strict).** Not Flexible, not Full.
Flexible makes Cloudflare talk plain HTTP to the origin, which combined with
`assume_ssl` above means the app believes every request is secure when it
isn't.

**The Hetzner firewall rule limiting 443 to Cloudflare's IP ranges is
load-bearing security, not tidiness.** The `CloudflareRealIp` middleware trusts
the `CF-Connecting-IP` header unconditionally. If 443 is open to the world,
anyone can set that header to whatever they like, and every rate limit keyed on
`request.remote_ip` — including rack-attack's login throttles — collapses.

## Secrets

**Kamal reads two files.** The committed `.kamal/secrets-common` holds one
`NAME=$NAME` line per secret and no values; the gitignored `.kamal/secrets`
holds the real values on the laptop. Kamal merges them in that order, so the
laptop file wins where it defines a name, and in CI — where only
`secrets-common` exists — every name resolves from the deploy job's
environment.

**`.kamal/secrets-common` must name every key listed under `env: secret`.**
Kamal stops with `Secret 'NAME' not found` rather than skipping it. This is the
step people forget when adding a *new* secret months later. A name that is in
`secrets-common` but not in `config/deploy.yml` is ignored, so extras there are
harmless; a missing one stops the deploy before anything ships.

A name whose value is blank is *not* an error — it resolves to an empty string.
The deploy job in `.github/workflows/ci.yml` guards against that explicitly,
with a fatal list and a warning list.

Inspect the file with `bin/secrets`, never with `cat` or `grep` —
`bin/secrets names .kamal/secrets` lists what's there and
`bin/secrets check NAME .kamal/secrets` says whether a name has a value
without printing it. A blank value satisfies `kamal setup` and then fails at
runtime, so "name present" and "value present" are different questions.
Printing the file puts live credentials in the session transcript; the
`PreToolUse` hook in `.claude/hooks/` blocks that. See CLAUDE.md § Secrets.

**The GitHub Actions deploy job needs `environment: production`** as a
top-level key on the job. Without it, environment-scoped secrets are invisible
and the deploy fails with empty credentials rather than a missing-secret error.

**GitHub Actions has two tiers of secret, and a job sees only one of them.**
Environment secrets reach only the jobs that declare `environment: production`
— here, just `deploy`. Every other job (`test`, `schema_consistency`,
`system-test`) reads *repository* secrets instead, from Settings → Secrets and
variables → Actions → Repository secrets. A name that exists in both is
shadowed by the environment copy, and only for the deploy job.

Two things follow. First, a production credential belongs in the environment
tier, never the repository tier: repository secrets are readable by every job
on every pushed branch, including jobs from a pull request that edits
`ci.yml`. Second, the same name living in both tiers is a rotation trap — an
update applied to one copy leaves the other stale, and the jobs reading the
stale one fail at `db:test:prepare` with a decryption error that looks like a
database problem. `gh secret list` and `gh secret list --env production` print
names and last-updated dates without values, which is the quick way to spot a
stale copy.

**The way out of both is for CI to hold no production key at all.** Rails
resolves credentials per environment (`rails/application/configuration.rb:643`):
if `config/credentials/test.yml.enc` exists it is used, along with
`config/credentials/test.key`, and otherwise the shared `credentials.yml.enc`
and `config/master.key` are. So the test environment can be given its own
credentials holding only dummy values, with its key committed to the repo —
CI then needs no `RAILS_MASTER_KEY` at all, and contributors need nothing
distributed to run specs. Production is untouched: no `production.yml.enc`
exists, so it keeps falling back to the shared file.

Two consequences worth keeping in mind:

- **The env var name does not vary by environment.** `Rails.application.encrypted`
  hard-codes `env_key: "RAILS_MASTER_KEY"` (`rails/application.rb:516`), and the
  env var wins over the key file. Setting it anywhere — a CI job, a `.env` line
  — applies the production key to `test.yml.enc` and breaks decryption.
- **The fallback is per file, not per key.** A credential present in
  `credentials.yml.enc` but missing from `test.yml.enc` reads as `nil` rather
  than falling through, and raises the first time something asks for it
  (`active_record/encryption/config.rb:44`). Anything read during boot has to
  exist in both.

Set-up steps for a project that has not done this yet are in
`rails-setup/references/github_secrets.md` § "Test jobs and credentials"
(that skill is deleted after launch; this section is the lasting copy).

## Logging

**The `semantic_logger.rb` initializer must replace exceptions, not mutate
them.** Exceptions are frozen in current Rubies, so `set_backtrace(nil)` on an
existing exception raises `FrozenError` — turning a logging concern into a
crash.

The working shape is: build a new exception of the same class with the same
message, `set_backtrace` on *that*, and assign it back to `log.exception`.
`config/initializers/semantic_logger.rb` in this repo already does it that way
— read the file rather than reconstructing it from this description. (The
`rails-setup` skill carries the same code as a starting template, but that
skill is deleted after launch; the app's own initializer is the lasting copy.)
