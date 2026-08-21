# Dockerfile patches

The Dockerfile that ships from `rails new` (and from rails-base) needs two
edits before it'll build under Kamal.

## 1. Set `RUBY_VERSION` to match `.ruby-version`

```dockerfile
ARG RUBY_VERSION=4.0.5   # match the project's .ruby-version
```

## 2. Stuff the `assets:precompile` step with dummy env vars

The stock line from `rails new` looks like:

```dockerfile
RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile
```

Replace it with:

```dockerfile
RUN DATABASE_URL=postgresql://dummy \
    SECRET_KEY_BASE_DUMMY=1 \
    AWS_BUCKET=dummy \
    AWS_ACCESS_KEY_ID=dummy \
    AWS_SECRET_ACCESS_KEY=dummy \
    CLOUDFLARE_ACCOUNT_ID=dummy \
    ./bin/rails dartsass:build assets:precompile
```

**Why so many dummies.** `assets:precompile` in production boots Rails
in production mode, which eager-loads the full app — including
initializers and `config/storage.yml`. Any gem that validates its
configuration at boot will blow up at this step if its env vars are
empty, even though the build environment has no real credentials yet
(the master key isn't a build ARG; storage / API credentials live in
`.kamal/secrets` and are only available at runtime).

The specific failure modes:

- **`DATABASE_URL=postgresql://dummy`** — `rails new`'s default config
  needs a parseable URI to pick a database adapter at boot. The URL is
  never connected to.
- **`SECRET_KEY_BASE_DUMMY=1`** — Rails 7+ documented shim: skips the
  master-key-required boot path in production.
- **`AWS_BUCKET=dummy`** — Active Storage loads `config/storage.yml`'s
  `cloudflare:` stanza at boot; `aws-sdk-s3`'s lazy hook validates
  `name:` and raises `missing required option :name` if it's blank.
- **`AWS_ACCESS_KEY_ID=dummy` + `AWS_SECRET_ACCESS_KEY=dummy`** —
  without these, `aws-sdk-s3` falls back to EC2 instance metadata
  lookup (which takes 60+ seconds to time out inside a Docker build
  with no network to EC2 metadata).
- **`CLOUDFLARE_ACCOUNT_ID=dummy`** — needed to interpolate the
  `endpoint:` URL in `storage.yml` so `aws-sdk-s3` doesn't crash on
  a malformed endpoint string.
- **`dartsass:build` explicit** — `assets:precompile` triggers
  `dartsass:build` via an enhance hook, but listing it explicitly means
  a Sass compile error fails the Docker build with a clear message
  instead of producing a missing `application.css` at runtime (which
  manifests as a confusing 500 in Sentry once a real request hits
  prod).

**General principle**: any gem whose initializer or eager-load path
reads `ENV["X"]` and crashes-on-blank needs an `X=dummy` here. If you
add a gem later that does this (likely candidates: SMTP-credential
validators, Sentry DSN validators that aren't lazy, anything that
hits its API at boot), add another `X=dummy` to this RUN line. The
failure mode is brutal: the precompile failure manifests **5+ minutes
into the Docker build** after the bundle install completes, so the
iteration loop is long.

### This is not only a Docker concern

**Every step that boots the app without a `.env` needs the same
dummies** — the Docker build is just the first one you hit. `ci.yml`'s
`lint` job is the second: `bin/rails zeitwerk:check` eager-loads all
paths, builds the S3 service from `config/storage.yml`, and fails the
same way, with `Aws::InstanceProfileCredentials::TokenRetrivalError`
followed by `ArgumentError: missing required option :name`.

`dotenv-rails` loads `.env` in development, so a developer's machine
always has these variables and running the identical command locally
proves nothing. Reproduce a CI boot step by blanking them:

```bash
AWS_BUCKET= RAILS_ENV=development SECRET_KEY_BASE_DUMMY=1 bin/rails zeitwerk:check
```

When adding a CI step that boots Rails, copy the `env:` block from the
`lint` job rather than deriving it again.

## 3. `bin/docker-entrypoint` — capture stderr into the log pipeline

rails-base ships `bin/docker-entrypoint` with a critical last line:

```bash
exec "${@}" 2>&1
```

The `2>&1` merges stderr into stdout. **Do not remove it.** Background
Ruby threads that die after `Thread.current.report_on_exception = true`
write their backtraces to stderr — gems like SolidCable do this for
their polling listeners. Without the redirect, those backtraces go
nowhere (Vector tails stdout for the BetterStack pipeline, not stderr),
and a dying thread leaves zero trace.

**Real bug this caught:** SolidCable's listener thread crashed at
startup from a YAML parsing footgun in `cable.yml` (`polling_interval:
0.5` parsed as Float, not seconds). The only observable symptom was
"Turbo Stream broadcasts never reach the browser" — no logs, no errors,
just absence. Adding the `2>&1` surfaced the actual `NoMethodError`
instantly.

Keep the redirect permanently. Future background-thread deaths will
need it too. The full diagnostic playbook lives in the `rails-turbo`
skill (in projects forked from rails-base) under
`broadcasts-and-streams.md` § "SolidCable in production."

## Related: `.gitignore` for `app/assets/builds`

Compiled CSS is not committed. The `.gitignore` rule MUST use the glob
form so the `.keep` exception works:

```gitignore
/app/assets/builds/*
!/app/assets/builds/.keep
```

NOT `/app/assets/builds` — without the `/*` suffix, git ignores the whole
directory and `.keep` never makes it in. The directory then doesn't exist
in the Docker build context, and Propshaft has nowhere to write compiled
CSS during precompile.
