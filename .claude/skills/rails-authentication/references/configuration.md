# Configuration: env, third-party services, infrastructure

Everything outside `app/` and `db/`: where secrets live, how third-party accounts get registered, and how the Cloudflare real-IP middleware fits in.

## Table of contents

- Required configuration values
- Where each value lives
- Local development setup
- Boot-time validation initializer
- Log filter initializer
- reCAPTCHA v3 setup
- Mail: Brevo, and DNS on `mail.playempire.net`
- Cloudflare in front: DNS, firewall, real-IP middleware (the most easily missed item in the build)
- Logging (rails_semantic_logger)
- Sentry recommendations
- GitHub Actions secrets — checklist

---

## Required configuration values

Every value is an environment variable, read with `ENV[...]`. This project keeps
no app secret in Rails' encrypted credentials.

| Value | Notes |
|---|---|
| `SIGNUP_SHARED_SECRET` | The "secret word" the gate form checks. |
| `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `_DETERMINISTIC_KEY`, `_KEY_DERIVATION_SALT` | Required by `encrypts :address` on `EmailAddress`, in **every** environment. `bin/rails db:encryption:init` generates them. Set in `config/application.rb`; see `references/email_addresses.md`. |
| `EMAIL_HMAC_KEY` | Key for `EmailIdentity.hmac`, the lookup digest for the `EmailAddress` table. `SecureRandom.hex(32)`. **Must not change once rows exist** — rotating it orphans every existing lookup. |
| `RECAPTCHA_SITE_KEY` | Public: it ships to the browser. |
| `RECAPTCHA_SECRET_KEY` | Server-side only. |
| `BREVO_SMTP_KEY` | Server-side only. `BREVO_SMTP_LOGIN`, the SMTP user name, goes with it and is not a secret. |

The mailer URLs' host (`playempire.net`) and the From address
(`no-reply@mail.playempire.net`) are literals, in
`config/environments/production.rb` and `app/mailers/application_mailer.rb`. The
From address must be at `mail.playempire.net`, the domain Brevo signs for.

## Where each value lives

In production, each comes from `config/deploy.yml` (`env: clear:` for public
values, `env: secret:` for the rest), which the deploy job fills from GitHub's
`production` environment. `rails-secrets`' `references/secret-map.md` says where
each credential lives and who can read it.

## Local development setup

`dotenv-rails` loads the gitignored dotenv file into `ENV` at boot in development
and test, and the committed example file lists every name. CLAUDE.md § Secrets
says how to check and set values without printing them.

`RecaptchaVerifier` makes no network call unless `config.x.enable_recaptcha` is
true, so the forms work in development with the two reCAPTCHA values blank.

A blank reCAPTCHA **site key** produces no server error: it is only read in the
browser, and `RecaptchaVerifier` refuses the resulting blank token by design. It
is read in one place, `ApplicationController#recaptcha_site_key`, and the
boot-time check below covers both halves of the pair, so a missing value fails at
boot rather than silently at request time.

## Boot-time validation initializer

`config/initializers/auth_env.rb` stops a production boot when a required value
is blank or `config.x.enable_recaptcha` isn't true, so a misconfigured deploy
fails at boot, not on the first user request. It returns early while
`SECRET_KEY_BASE_DUMMY` is set, because the Docker build's `assets:precompile`
step runs without these values. Add each new required value to its list.

### Every new required value has to reach three places

A value this skill introduces — `SIGNUP_SHARED_SECRET`, `EMAIL_HMAC_KEY`, the
three `ACTIVE_RECORD_ENCRYPTION_*` keys — is needed in three separate places, and
wiring up two of them is the common mistake:

1. **Local development and test** — `.env`, or the per-environment credentials
   file, depending on which pattern above the project uses.
2. **Production** — the `production`-environment GitHub secrets, read by the
   deploy job.
3. **CI's `test` and `system-test` jobs** — these check out the repo with no
   `.env` (it is gitignored) and, correctly, no access to production's secrets.

The third is the one that gets missed, because specs pass locally against
`.env` and nothing signals the gap until CI runs. The failure is a bare
`KeyError: key not found` from an `ENV.fetch` in application code, or from a
spec that reads the expected value the same way — and nothing in the message
names which of the three places was missed.

Add a harmless dummy to each job's `env:` block, following the pattern the
`lint` job's `zeitwerk:check` step already uses:

```yaml
# .github/workflows/ci.yml — the test and system-test jobs
env:
  RAILS_ENV: test
  DATABASE_URL: postgres://postgres:postgres@localhost:5432
  SIGNUP_SHARED_SECRET: dummy
  EMAIL_HMAC_KEY: dummy
```

Any short fixed string works: reCAPTCHA never fires outside production
(`config.x.enable_recaptcha` is only `true` there), and `EmailAddress` and
`SignupSession` need only *some* string to hash with. The three encryption keys
need dummies here like everything else. Active Record derives its keys from the string it is
given, so a short fixed word works in test.

Not every job needs them. `lint`'s `zeitwerk:check` and the
`schema_consistency` job eager-load the app without these values and pass,
because loading the `EmailAddress` class is not the same as calling it. Only
jobs that run specs touching signup need the dummies.

Reproduce CI's environment locally rather than waiting on a round trip — by
setting the dummies on the command line, **not** by unsetting the real values.
`dotenv-rails` loads `.env` in the test environment as well as development, so
`env -u NAME` just lets `.env` put the value back. It leaves alone a name the
process environment already has (`overwrite: false`), so assigning wins:

```bash
SIGNUP_SHARED_SECRET=dummy EMAIL_HMAC_KEY=dummy bundle exec rspec
```

For the stricter case — the variable set to nothing, which is what a missing
GitHub secret produces — assign an empty string rather than unsetting, for the
same reason:

```bash
SIGNUP_SHARED_SECRET= EMAIL_HMAC_KEY= bundle exec rspec
```

Checked against dotenv 3.2.0 in 2026-08.

This initializer is the single place where production prerequisites are enforced. There is no separate `config/initializers/recaptcha.rb` — folding the captcha check in here keeps the failure modes in one file.

The `config.x.enable_recaptcha` flag itself is set in `config/environments/production.rb`:

```ruby
# config/environments/production.rb
config.x.enable_recaptcha = true
```

Dev and test leave it unset, and the `RecaptchaVerifier` wrapper returns `true` immediately without calling Google. Note: in Rails 8, `config.x` auto-vivifies any unset key as an empty `OrderedOptions` object (truthy), so the check must be `== true` — a bare truthiness test won't work. See `references/controllers.md` § reCAPTCHA wrapper for the rationale (decouples "feature is on" from "credential happens to be set").

## Log filter initializer

Bearer tokens (`secret_token`) appear in `/signup/verify?secret_token=...` and `/password_reset/edit?secret_token=...`. Anyone with read access to your logs could replay those URLs within the 24-hour window.

`config/initializers/filter_parameter_logging.rb` lists the filtered names.
`:secret_token` is this app's addition; `:email`, which catches `email_address`,
is in Rails' default list and has to stay. It applies to every request, so dropping it would log the address of everyone who signs up or signs in. The same list also feeds `ActiveRecord::Base.filter_attributes`, so a console `inspect` shows `email_address: [FILTERED]`; the attribute itself still reads normally. Rails 7.1+ filters these from query-string params in the "Started GET ..." log line as well as the "Parameters:" line — that's why we use a query string and not a path segment. Path segments are NOT filtered out of access log URLs.

A spec must assert this end-to-end (see `references/specs.md`).

---

## reCAPTCHA v3 setup

1. Register at https://www.google.com/recaptcha/admin/create
2. **Pick reCAPTCHA v3 specifically.** Not v2. Not Enterprise. They are not interchangeable.
3. Add the production hostname AND `localhost` as allowed domains.
4. Copy the site key and secret key.
5. Site key → `RECAPTCHA_SITE_KEY`. It's safe to embed in HTML.
6. Secret key → `RECAPTCHA_SECRET_KEY`. Server-side only — never ship to JS.
7. Score threshold is 0.5 by default in the wrapper service. v3 returns 0.0–1.0; below 0.5 generally indicates bot activity. Tune later if false positives are annoying.

The wrapper service (see `references/controllers.md` § reCAPTCHA wrapper) fails closed in production and is bypassed in dev/test via the `config.x.enable_recaptcha` flag. You can defer registering reCAPTCHA until you're actually ready to test the captcha flow — even then, you control whether your test environment exercises it by toggling the flag, not by setting or unsetting credentials.

---

## Mail: Brevo, and DNS on `mail.playempire.net`

### Why a separate `mail.` subdomain

- Deliverability isolation: bad reputation on email doesn't affect web traffic
- DMARC alignment is cleaner with a dedicated mail subdomain
- Cookies don't bleed: app cookies on `playempire.net` are not shared with `mail.playempire.net`

### Brevo: DNS records and dashboard

Brevo generates the records itself, so copy exactly what it shows rather than
anything written here. Every one is DNS only (Cloudflare's proxy off): proxying
them breaks the SPF and DKIM lookups.

1. Add `mail.playempire.net` on the Domains page (`app.brevo.com/senders/domain/list`),
   not the apex. Add every record Brevo lists, proxy OFF.
2. Every From address the app uses must be at an authenticated domain. For SMTP
   relay mail that is all Brevo needs; no Senders-page entry per address
   (observed 2026-10-03; see `rails-stack`'s `references/gems.md`).
3. Generate an **SMTP key** (SMTP & API → SMTP), not an API key. The page also
   shows the SMTP login, a synthetic `<id>@smtp-brevo.com` address that is not
   the signup email. Store them as `BREVO_SMTP_KEY` and `BREVO_SMTP_LOGIN`.

The `rails-stack` skill's `references/gems.md` § "Transactional email" has the
rest of Brevo's rules, including what a `535` from `Net::SMTP` means.

### Action Mailer config

Production's settings are in `config/environments/production.rb`.

`enable_starttls: :always` refuses to log in without TLS. The more common
`enable_starttls_auto: true` uses TLS only if the server's reply offers it, so if
that offer is missing, the SMTP key goes out in plain text. (Read in mail
2.9.1 and net-smtp 0.5.1, 2026-12-16; not tried against Brevo's server.)

<!-- forty-dollar-claim: config/environments/production.rb has "enable_starttls: :always" when config/environments/production.rb has "smtp-relay.brevo.com" -->

Development delivers with `letter_opener` and sets
`config.action_mailer.raise_delivery_errors = true`
(`config/environments/development.rb`).

`raise_delivery_errors` matters more here than in most apps, because this
skill's signup flow is unusable if mail silently doesn't arrive. Rails'
generated default is `false`, which swallows delivery-method exceptions inside
`Mail::Message#deliver`: the request succeeds, the row is written, the mailer
logs a fully rendered message, and no letter_opener tab opens, no file lands in
`tmp/letter_opener`, and nothing is logged as an error. Keep it `true`.

The exception this most often catches is "SMTP From address may not be blank",
from the `default from:` below resolving to `nil` or `""`.

Subject lines must NOT leak account state — "Welcome back" vs. "Welcome" is enumeration-adjacent. Keep them neutral.

---

## Cloudflare in front — the most easily missed item in the build

If this isn't right, **rack-attack throttles on Cloudflare's edge IPs, not the user's**. A single bot exhausts the throttle for every real user. You will not notice this until you are under attack.

It is also tempting to "fix" it in a `before_action` — for example `Current.ip_address = request.env["HTTP_CF_CONNECTING_IP"]`. **That is wrong.** rack-attack runs as Rack middleware *before* the controller stack, so anything done in a `before_action` is too late. The fix MUST happen at the middleware layer.

### DNS

`playempire.net`: A/AAAA → server, proxy ON ("orange cloud").

`mail.playempire.net` records: proxy OFF, as above.

### Firewall

On the app server (Hetzner, DigitalOcean, etc.):

- Port 443: restrict to Cloudflare's published IP ranges (https://www.cloudflare.com/ips/). This restriction is what makes the header trust below safe.
- Port 80: also restrict to Cloudflare's IP ranges. Let's Encrypt HTTP-01 challenges arrive *via* Cloudflare since DNS is proxied; you don't need direct LE access.
- Caveat: flipping any A record to DNS-only ("grey cloud") will break LE renewal until the firewall is loosened — LE doesn't publish a stable IP allowlist.
- Cloudflare's IP list rotates occasionally; plan a periodic refresh (calendar reminder, or automated sync).

### Middleware

`CloudflareRealIp` lives in `app/middleware/cloudflare_real_ip.rb`, with its spec in `spec/middleware/cloudflare_real_ip_spec.rb`. The reference copies live in the `rails-stack` skill: `references/cloudflare_real_ip.rb` and `references/cloudflare_real_ip_spec.rb`. Both files say where they go, and the middleware's header comment shows the two lines for `config/application.rb`. It must be inserted **before `ActionDispatch::RemoteIp`**, and the `require_relative` is needed because `app/middleware/` isn't autoloaded early enough for the middleware stack build.

On a project that already has the middleware, compare it with the template copy before relying on it. It has to rewrite X-Forwarded-For as well as `REMOTE_ADDR`, because `request.remote_ip` reads X-Forwarded-For (and `Forwarded`, and `Client-Ip`) before it falls back to `REMOTE_ADDR`. A version that sets only `REMOTE_ADDR` leaves `remote_ip` as the Cloudflare edge address. How the middleware decides a request came through Cloudflare, and why the firewall is still needed, is in `rails-stack` `references/configuration.md` § Cloudflare and the firewall.

After this, `request.remote_ip`, `req.ip` (rack-attack), and access logs all show the real client IP — no `before_action` patch needed anywhere.

### Spec

Copy `rails-stack` `references/cloudflare_real_ip_spec.rb` to `spec/middleware/cloudflare_real_ip_spec.rb`. It covers production's proxy chain (`"<Cloudflare edge>, 172.18.0.5"`), forged chains, the dropped `Forwarded` and `Client-Ip` headers, the result through a real `ActionDispatch::RemoteIp`, and the middleware order. The order assertion is what saves you when someone reorders the middleware stack later.

---

## Logging (rails_semantic_logger)

This skill assumes `rails_semantic_logger`, shipping JSON to stdout in production. The full setup — adding the gem, the `config.rails_semantic_logger.appenders` block with its `add_server`/`add` split, and the per-environment (`development.rb` / `production.rb`) tuning — is already done here, in `config/application.rb`, the environment files and `lib/short_exception_formatter.rb`, and `rails-stack`'s `references/configuration.md` § Logging describes the parts that are easy to get wrong. this section covers only what the **auth** layer depends on.

### `secret_token` redaction must survive the log pipeline

The point of filtering `secret_token` (§ Log filter initializer) is to keep bearer tokens out of logs — and that guarantee can silently break at the log-shipping layer. `filter_parameters` redacts the value in Rails' `Parameters: { ... }` hash, but a plain-text pipeline (Vector / Logstash / Fluentd with regex parsers) that re-parses the log line and reassembles the URL from its path or query string undoes that redaction downstream.

JSON appenders sidestep this: each line is already structured, every field is its own value, and `filter_parameters` redaction happens before JSON serialization — whatever the aggregator ingests is already filtered. That's the auth-specific reason to insist on JSON in production, not merely "a log aggregator."

`rails_semantic_logger` honors `filter_parameters` for the controller request payload (the `params:` field). URL query strings are filtered separately — by Rails' `Rails::Rack::Logger` middleware (the "Started GET ..." line), since Rails 7.1. Both layers filter before the value reaches an appender; the spec pyramid in `references/specs.md` covers both (an `ActiveSupport::ParameterFilter` unit test for semantic regressions, a SemanticLogger end-to-end test for plumbing regressions).

### Mail jobs carry the raw token: don't log their arguments

`UserMailer.with(..., raw_token: ...).verify_email.deliver_later` (and the
reset mail the same way) enqueues `ActionMailer::MailDeliveryJob` with the raw
`secret_token` among its arguments, and Active Job logs a job's arguments at
info level when it is enqueued and when it runs. `filter_parameters` doesn't
touch job arguments. Without the setting below, every verify and reset link's
token reaches the log aggregator, where it works until the token expires.

`config/initializers/job_argument_logging.rb` sets
`ActionMailer::MailDeliveryJob.log_arguments = false`.

<!-- forty-dollar-claim: config/**/*.rb has /MailDeliveryJob\.log_arguments\s*=\s*false/ when app/mailers/user_mailer.rb exists -->

`spec/jobs/job_argument_logging_spec.rb` fails without that line.

A webhook consumer job needs the same treatment for the address in its payload
(`references/webhooks.md` § "Rule 4").

### Debug level logs every recipient

At debug level, `rails_semantic_logger` logs `to`, `cc` and `bcc` for every
delivery, and Rails dumps the whole encoded message, body and verification
link included (`rails_semantic_logger` 5.2.0's
`action_mailer/log_subscriber.rb`, checked 2026-11-29). Production runs at
`info` (`config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")`), where
neither happens. Setting `RAILS_LOG_LEVEL=debug` in production to chase a
problem ships every address and every live `secret_token` link to the log
aggregator. Keep it short and set it
back.

### Capturing logs in specs

Integration tests that assert on log output (this skill has them — see `references/specs.md`) attach a per-test sink with `SemanticLogger.add_appender(io: StringIO.new, formatter: :json)`, then `SemanticLogger.flush` to drain the async queue. Don't enable a stdout appender in test config — the per-test appender is more controllable, and test otherwise logs to `log/test.log` as Rails defaults.

---

## Sentry recommendations

The skill assumes Sentry is already configured by the project. Two recommendations:

### 1. Sentry does not honor `filter_parameters` — know which layer protects what

`config/initializers/filter_parameter_logging.rb` protects the Rails **log**. It
does not protect Sentry. Sentry's request data is read straight off Rack, and
sentry-rails applies the Rails filter only in its log subscribers, so adding a
new sensitive field to `filter_parameters` gives it no protection on the Sentry
path at all.

Sentry is covered instead by the `data_collection` block in
`config/initializers/sentry.rb` — the app's own initializer is the lasting
copy. On sentry-ruby 7.x that block sets `http_bodies = []`, which drops the
request body outright, and the restrictive defaults keep the cookie jar off;
`Authorization` and `Cookie` headers are filtered by
`DataCollection::KeyValueCollection::SENSITIVE_DENY_LIST` whatever the mode. So
`secret_token`, `password`, and anything added later are covered without a name
list of your own.

Two consequences worth keeping in mind:

- **Adding a sensitive param needs no Sentry change**, only a `filter_parameters`
  entry for the log.
- **Setting `http_bodies` to anything but `[]` needs one**, because the body is
  sent whole or not at all on that path — the per-key deny list narrows what a
  collected body contains, but it is not a substitute for not collecting it.

Confirm the block is present before relying on this. See the `rails-stack`
skill's `references/gems.md` § sentry-rails for the trap that makes it
disappear silently: assigning `send_default_pii` anywhere in the initializer
rebuilds the whole `data_collection` object and discards it.

### 2. Suppress garbage-in errors at the rescue site, not via Sentry filters

Public-internet noise (bad email format hitting the mailer, bot probes hitting controllers) should be `rescue`'d where it's raised, with a warn log and a comment explaining why. Don't let it propagate to Sentry just to filter it later.

`ApplicationMailer` has one such rescue: a `Net::SMTPFatalError` whose reply says the recipient was rejected (5.1.1 / 5.1.3). Sender and authentication failures still raise (`references/mailer_and_views.md` § "Rescue only a rejected recipient"). CLAUDE.md § Authentication records why. Don't broaden any existing rescue to swallow more than its specific cause; that hides real bugs.

---

## GitHub Actions secrets — checklist

Click path: **repo → Settings → Environments → `production` → Add secret**.

Use the `production` environment, not the repository-wide page. Repository
secrets are readable by every job on every pushed branch; only the deploy job
declares `environment: production`, and it is the only job that should see
production credentials.

The stack-wide secrets (`RAILS_MASTER_KEY`, `SSH_PRIVATE_KEY`, database, mail,
storage) are whatever `config/deploy.yml` lists under `env:` — read that file
rather than any prose list. The tier rule and how CI avoids holding the
production master key are in `rails-stack`'s `references/configuration.md`
§ Secrets. There is no `KAMAL_REGISTRY_PASSWORD` secret to add: CI pushes to
ghcr.io with the built-in `GITHUB_TOKEN`.

What the auth stack adds on top:

- The three `ACTIVE_RECORD_ENCRYPTION_*` keys and `EMAIL_HMAC_KEY`
- `RECAPTCHA_SECRET_KEY`
- `RECAPTCHA_SITE_KEY` (public, but easier to keep alongside)
- `SIGNUP_SHARED_SECRET`

Reminders:
- Secrets are not visible to PR builds from forks — fine for deploy, can bite tests.
- A rolling Kamal deploy picks up new env on the next push. To rotate without downtime, update the secret, then trigger a deploy.
- Anything the Dockerfile's precompile step needs must reach the build, not just the runtime container.
