# Configuration: env, third-party services, infrastructure

Everything outside `app/` and `db/`: where secrets live, how third-party accounts get registered, and how the Cloudflare real-IP middleware fits in.

## Table of contents

- Required configuration values
- Where each value lives (env vars vs. credentials vs. GitHub Actions secrets)
- Local development setup (`.env` or development credentials)
- Boot-time validation initializer
- Log filter initializer
- reCAPTCHA v3 setup
- Mail provider (Resend or Brevo) + DNS setup on `mail.<root-domain>`
- Cloudflare in front: DNS, firewall, real-IP middleware (the most easily missed item in the build)
- Logging (rails_semantic_logger)
- Sentry recommendations
- GitHub Actions secrets — checklist

---

## Required configuration values

The skill needs the following, regardless of where you store them:

| Value | Notes |
|---|---|
| `SIGNUP_SHARED_SECRET` | The "secret word" the gate form checks. Pick something memorable to the project owner. |
| `active_record_encryption` keys | Three values — `primary_key`, `deterministic_key`, `key_derivation_salt` — required by `encrypts :address` on `EmailAddress`. `bin/rails db:encryption:init` generates them and prints the YAML. Needed in **every** environment, not just production. See `references/email_addresses.md`. |
| `email_hmac_key` | Key for `EmailIdentity.hmac` — the lookup digest for the `EmailAddress` table. `SecureRandom.hex(32)`. **Must not change once rows exist** — rotating it orphans every existing lookup. Credential, not a public env var. See `references/email_addresses.md`. |
| `RECAPTCHA_SITE_KEY` | Public-ish (it ships to the browser). Can live in `env.clear` or credentials. |
| `RECAPTCHA_SECRET_KEY` | Server-side only. |
| `RESEND_API_KEY` or `BREVO_SMTP_KEY` | Server-side; whichever provider the project uses. Brevo also needs `BREVO_SMTP_LOGIN`, the SMTP user name, which is not a secret. |
| App host (`APP_HOST` or similar) | The production hostname for mailer URL options, e.g. `app.example.com`. |
| Mail-from address | e.g. `"App Name <noreply@mail.example.com>"`. |
| `RAILS_MASTER_KEY` | Required at deploy/build time so the running container can decrypt `credentials.yml.enc`. |
| Sentry DSN | Assumed already wired by the project. |

## Where each value lives

Rule of thumb:

- **Build/deploy-time values → GitHub Actions secrets + `.kamal/secrets-common`.** These are needed by the Dockerfile (for `assets:precompile`), by the GHA workflow itself, by Kamal proxy config, or for registry login. They include the registry password, the SSH key, and `RAILS_MASTER_KEY`. Rails encrypted credentials are NOT readable in those contexts.
- **App-runtime secrets → either credentials OR env vars.** The skill takes no strong position. reCAPTCHA secret, signup shared secret, the mail provider's key, Sentry DSN. Pick one accessor pattern and stay consistent within the project.
- **Public-ish runtime values** (`APP_HOST`, mail FQDN, etc.) are fine in `env.clear:` in `config/deploy.yml` or in credentials — author's choice.

The single point everyone gets wrong: **boot-time guards that read `Rails.application.credentials` must wrap with `ENV["SECRET_KEY_BASE_DUMMY"].blank?`**. During the Docker `assets:precompile` step the master key isn't a build ARG, so credential reads return `nil` and any boot-time `raise` crashes the build.

## Local development setup

The skill needs values to be readable from the running app in dev (and from CI in test). There are two parallel mechanisms; **the two patterns aren't interchangeable in the way they look — one feeds `ENV[...]`, the other feeds `Rails.application.credentials.dig(...)`**, and your accessor pattern in code has to match.

### Pattern A — `.env` file with `dotenv-rails`

`dotenv-rails` auto-loads `.env` (and `.env.development`, `.env.test`) into `ENV` at boot in dev and test. App code reads via `ENV["FOO"]`.

```ruby
# Gemfile
group :development, :test do
  gem "dotenv-rails"
end
```

Commit `.env.example` listing every key the project needs. Gitignore `.env`.

In production, **`.env` is not used** — env vars come from `config/deploy.yml` (`env.clear:` and `env.secret:`), populated by GitHub Actions secrets at deploy time. Same `ENV[...]` reads in app code; different source per environment.

### Pattern B — Rails encrypted credentials, with per-environment files

`rails credentials:edit` writes to **`config/credentials.yml.enc`** by default — that's the **shared** file applied to every environment. App code reads via `Rails.application.credentials.dig(:foo, :bar)`. Useful for genuinely cross-environment secrets, but it does NOT give you different values in dev vs. prod.

To get dev-only values (the parallel to a `.env` file), use the per-environment form, which writes to a separate encrypted file Rails picks up only in that env:

```sh
EDITOR=vim rails credentials:edit --environment development
EDITOR=vim rails credentials:edit --environment production
```

This produces `config/credentials/development.yml.enc` and `config/credentials/production.yml.enc`, each with its own master key (`config/credentials/development.key`, `config/credentials/production.key`). Rails layers per-environment values **on top of** the shared file — same `Rails.application.credentials.dig(...)` accessor in app code, different values per env. Gitignore the `.key` files; commit the `.enc` files.

```yaml
# config/credentials/development.yml.enc — sample structure (decrypted view)
recaptcha:
  site_key:   "..."
  secret_key: "..."
signup:
  shared_secret: "..."
resend:            # on Brevo instead: brevo: { smtp_login: "...", smtp_key: "..." }
  api_key: "..."
app:
  host: "localhost:3064"   # this project's web port (config/puma.rb)
mail:
  from: "App Name <noreply@mail.example.com>"
```

In production the master key for the production credentials file lives in `RAILS_MASTER_KEY` in GitHub Actions secrets (or `config/credentials/production.key` locally for whoever edits production secrets).

### Either way

The reCAPTCHA wrapper bypasses the network call entirely when `config.x.enable_recaptcha` is unset (dev/test default), so neither pattern requires reCAPTCHA to be registered before forms can be tested. See `references/controllers.md` § reCAPTCHA wrapper.

Pick one accessor pattern (`ENV[...]` or `Rails.application.credentials.dig(...)`) and stay consistent within a project. Mixing both works but makes the source noisy and easy to forget when someone adds a new value.

The reCAPTCHA **site key** matters most here: it's only read client-side, so a blank or misconfigured value produces no server error — `RecaptchaVerifier` fails closed on the resulting blank token by design. Keep the accessor uniform across every controller that reads it, and let the boot-time check below cover **both** halves of the pair (site key and secret) so a missing value fails at boot rather than silently at request time.

## Boot-time validation initializer

```ruby
# config/initializers/auth_env.rb
return if ENV["SECRET_KEY_BASE_DUMMY"].present?  # Docker assets:precompile — credentials unreadable
return unless Rails.env.production?

required = {
  "RECAPTCHA site key"   => Rails.application.credentials.dig(:recaptcha, :site_key),
  "RECAPTCHA secret"     => Rails.application.credentials.dig(:recaptcha, :secret_key),
  "Signup shared secret" => Rails.application.credentials.dig(:signup, :shared_secret),
  "Mail provider key"    => Rails.application.credentials.dig(:resend, :api_key),   # Brevo: dig(:brevo, :smtp_key)
  "Email HMAC key"       => Rails.application.credentials.dig(:email_hmac_key),
  "Encryption primary key" => Rails.application.credentials.dig(:active_record_encryption, :primary_key),
}

missing = required.select { |_, v| v.blank? }.keys
raise "Missing required production credentials: #{missing.join(', ')}" if missing.any?

unless Rails.application.config.x.enable_recaptcha == true
  raise "config.x.enable_recaptcha must be true in production (set in config/environments/production.rb)"
end
```

Adjust the source (credentials vs. ENV) to match your accessor pattern. The point is: a misconfigured deploy fails immediately at boot, not on the first user request.

### Every new required value has to reach three places

A value this skill introduces — `SIGNUP_SHARED_SECRET`, `email_hmac_key`, the
three `active_record_encryption` keys — is needed in three separate places, and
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
`SignupSession` need only *some* string to hash with. Encryption keys follow whichever
route the project took (`references/email_addresses.md` has both). Kept in
credentials, the test environment gets its own credentials file rather than a
dummy env var; kept in `ENV`, they need dummies here like everything else —
`ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `_DETERMINISTIC_KEY` and
`_KEY_DERIVATION_SALT`. Active Record derives its keys from the string it is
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

```ruby
# config/initializers/filter_parameter_logging.rb
Rails.application.config.filter_parameters += [
  :passw,         # catches password, password_confirmation, etc.
  :secret_token,
  :token,
  :_key,
  :crypt,
  :salt,
  :certificate,
  :otp,
  :ssn,
]
```

The Rails default already includes `:passw` and a few others; add `:secret_token` explicitly. Rails 7.1+ filters these from query-string params in the "Started GET ..." log line as well as the "Parameters:" line — that's why we use a query string and not a path segment. Path segments are NOT filtered out of access log URLs.

A spec must assert this end-to-end (see `references/specs.md`).

---

## reCAPTCHA v3 setup

1. Register at https://www.google.com/recaptcha/admin/create
2. **Pick reCAPTCHA v3 specifically.** Not v2. Not Enterprise. They are not interchangeable.
3. Add the production hostname AND `localhost` as allowed domains.
4. Copy the site key and secret key.
5. Site key → `RECAPTCHA_SITE_KEY` (or `credentials.recaptcha.site_key`). It's safe to embed in HTML.
6. Secret key → `RECAPTCHA_SECRET_KEY` (or `credentials.recaptcha.secret_key`). Server-side only — never ship to JS.
7. Score threshold is 0.5 by default in the wrapper service. v3 returns 0.0–1.0; below 0.5 generally indicates bot activity. Tune later if false positives are annoying.

The wrapper service (see `references/controllers.md` § reCAPTCHA wrapper) fails closed in production and is bypassed in dev/test via the `config.x.enable_recaptcha` flag. You can defer registering reCAPTCHA until you're actually ready to test the captcha flow — even then, you control whether your test environment exercises it by toggling the flag, not by setting or unsetting credentials.

---

## Mail provider + DNS setup on `mail.<root-domain>`

Resend or Brevo. This project uses Brevo — see CLAUDE.md § Authentication.
The subdomain reasoning and the Cloudflare rule apply to both; the records,
dashboard, and delivery method differ.

### Why a separate `mail.` subdomain

- Deliverability isolation: bad reputation on email doesn't affect web traffic
- DMARC alignment is cleaner with a dedicated mail subdomain
- Cookies don't bleed: app cookies on `app.example.com` are not shared with `mail.example.com`

### DNS records — Resend

Add at the registrar / Cloudflare:

| Record | Host | Value | Cloudflare proxy |
|---|---|---|---|
| TXT (SPF) | `mail.example.com` | `v=spf1 include:_spf.resend.com -all` | OFF (DNS only) |
| CNAME (DKIM) | (Resend gives you the host + value) | (Resend gives you) | OFF |
| TXT (DMARC) | `_dmarc.example.com` | `v=DMARC1; p=quarantine; rua=mailto:dmarc@example.com` | OFF |
| MX | `mail.example.com` | Optional — only if you want bounces routed back to you | OFF |

**Cloudflare specifics, either provider:** the proxy ("orange cloud") MUST be off for these records. They are DNS only. Proxying breaks SPF/DKIM lookup and the provider's deliverability.

### Resend dashboard

1. Sign up at resend.com.
2. Add a domain — use `mail.example.com`, not the apex.
3. Verify the domain (Resend will check the DNS records exist).
4. Generate an API key. Store as `RESEND_API_KEY`.

### Brevo: DNS records and dashboard

Brevo generates the records itself, so copy exactly what it shows rather than
anything written here.

1. Add `mail.example.com` on the Domains page (`app.brevo.com/senders/domain/list`),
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

```ruby
# config/environments/production.rb — Resend
config.action_mailer.delivery_method = :resend     # via the resend gem
config.action_mailer.default_url_options = { host: ENV["APP_HOST"], protocol: "https" }
```

```ruby
# config/environments/production.rb — Brevo (Action Mailer's own SMTP; no gem)
config.action_mailer.delivery_method = :smtp
config.action_mailer.smtp_settings = {
  address:              "smtp-relay.brevo.com",
  port:                 587,
  authentication:       :login,
  enable_starttls_auto: true,
  user_name:            ENV["BREVO_SMTP_LOGIN"],
  password:             ENV["BREVO_SMTP_KEY"],
}
config.action_mailer.default_url_options = { host: ENV["APP_HOST"], protocol: "https" }
```

```ruby
# config/environments/development.rb
config.action_mailer.delivery_method = :letter_opener
config.action_mailer.default_url_options = { host: "localhost", port: 3000 }
config.action_mailer.raise_delivery_errors = true   # rails-base already sets this
```

`raise_delivery_errors` matters more here than in most apps, because this
skill's signup flow is unusable if mail silently doesn't arrive. Rails'
generated default is `false`, which swallows delivery-method exceptions inside
`Mail::Message#deliver`: the request succeeds, the row is written, the mailer
logs a fully rendered message, and no letter_opener tab opens, no file lands in
`tmp/letter_opener`, and nothing is logged as an error. rails-base ships `true`
in `config/environments/development.rb` — confirm it survived any edits to that
file.

The exception this most often catches is "SMTP From address may not be blank",
from the `default from:` below resolving to `nil` or `""`.

```ruby
# config/environments/test.rb
config.action_mailer.default_url_options = { host: "www.example.com" }  # Rails default; leave alone
```

Default sender (in `ApplicationMailer`) uses the from-address value; whichever source
it reads, give it a literal fallback so it is never blank — a missing credentials key
yields `nil` and a `.env` name copied from `.env.example` yields `""`, which `ENV.fetch`
with a default block will not replace. Use `ENV["MAIL_FROM"].presence || "..."`. (See the
`rails-secrets` skill's `references/secret-map.md` § "The blank-value trap".) Subject lines must NOT leak account state — "Welcome back" vs. "Welcome" is enumeration-adjacent. Keep them neutral.

---

## Cloudflare in front — the most easily missed item in the build

If this isn't right, **rack-attack throttles on Cloudflare's edge IPs, not the user's**. A single bot exhausts the throttle for every real user. You will not notice this until you are under attack.

It is also tempting to "fix" it in a `before_action` — for example `Current.ip_address = request.env["HTTP_CF_CONNECTING_IP"]`. **That is wrong.** rack-attack runs as Rack middleware *before* the controller stack, so anything done in a `before_action` is too late. The fix MUST happen at the middleware layer.

### DNS

App subdomain (`app.example.com`): A/AAAA → server, proxy ON ("orange cloud").

`mail.example.com` records: proxy OFF, as above.

### Firewall

On the app server (Hetzner, DigitalOcean, etc.):

- Port 443: restrict to Cloudflare's published IP ranges (https://www.cloudflare.com/ips/). This restriction is what makes the header trust below safe.
- Port 80: also restrict to Cloudflare's IP ranges. Let's Encrypt HTTP-01 challenges arrive *via* Cloudflare since DNS is proxied; you don't need direct LE access.
- Caveat: flipping any A record to DNS-only ("grey cloud") will break LE renewal until the firewall is loosened — LE doesn't publish a stable IP allowlist.
- Cloudflare's IP list rotates occasionally; plan a periodic refresh (calendar reminder, or automated sync).

### Middleware

`app/middleware/cloudflare_real_ip.rb`:

```ruby
class CloudflareRealIp
  HEADER = "HTTP_CF_CONNECTING_IP".freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    if (real_ip = env[HEADER]) && !real_ip.empty?
      env["REMOTE_ADDR"] = real_ip
    end
    @app.call(env)
  end
end
```

Wire it in `config/application.rb`:

```ruby
require "rails/all"
require_relative "../app/middleware/cloudflare_real_ip"

module App
  class Application < Rails::Application
    config.load_defaults 8.1

    # Trust Cloudflare's CF-Connecting-IP as the real client IP. Must run before
    # ActionDispatch::RemoteIp so request.remote_ip and rack-attack's req.ip both
    # see the user's IP, not Cloudflare's edge. Safe because port 443 on the app
    # server is firewalled to Cloudflare's published ranges only.
    config.middleware.insert_before ActionDispatch::RemoteIp, CloudflareRealIp
  end
end
```

The `require_relative` is necessary because `app/middleware/` files aren't autoloaded early enough for the middleware stack build. After this, `request.remote_ip`, `req.ip` (rack-attack), and access logs all show the real client IP — no `before_action` patch needed anywhere.

### Spec

```ruby
# spec/requests/cloudflare_real_ip_spec.rb
require "rails_helper"

RSpec.describe CloudflareRealIp do
  let(:downstream) { ->(env) { [ 200, {}, [ env["REMOTE_ADDR"] ] ] } }
  let(:middleware) { described_class.new(downstream) }

  it "rewrites REMOTE_ADDR from CF-Connecting-IP when present" do
    env = { "REMOTE_ADDR" => "127.0.0.1", "HTTP_CF_CONNECTING_IP" => "203.0.113.42" }
    _, _, body = middleware.call(env)
    expect(body.first).to eq("203.0.113.42")
  end

  it "leaves REMOTE_ADDR untouched when the header is absent" do
    env = { "REMOTE_ADDR" => "127.0.0.1" }
    _, _, body = middleware.call(env)
    expect(body.first).to eq("127.0.0.1")
  end

  it "ignores an empty CF-Connecting-IP header" do
    env = { "REMOTE_ADDR" => "127.0.0.1", "HTTP_CF_CONNECTING_IP" => "" }
    _, _, body = middleware.call(env)
    expect(body.first).to eq("127.0.0.1")
  end
end

RSpec.describe "Cloudflare real-IP middleware order" do
  it "runs before ActionDispatch::RemoteIp" do
    stack      = Rails.application.middleware.middlewares.map { |m| m.klass.to_s }
    cf_idx     = stack.index("CloudflareRealIp")
    remote_idx = stack.index("ActionDispatch::RemoteIp")

    expect(cf_idx).not_to be_nil, "CloudflareRealIp middleware not in stack"
    expect(remote_idx).not_to be_nil
    expect(cf_idx).to be < remote_idx
  end
end
```

The order assertion is what saves you when someone reorders the middleware stack later.

---

## Logging (rails_semantic_logger)

This skill assumes `rails_semantic_logger`, shipping JSON to stdout in production. The full setup — adding the gem, the `config.rails_semantic_logger.appenders` block with its `add_server`/`add` split, and the per-environment (`development.rb` / `production.rb`) tuning — is already done here: `config/initializers/semantic_logger.rb` is the lasting copy, and `rails-stack`'s `references/configuration.md` § Logging describes the parts that are easy to get wrong. this section covers only what the **auth** layer depends on.

### `secret_token` redaction must survive the log pipeline

The point of filtering `secret_token` (§ Log filter initializer) is to keep bearer tokens out of logs — and that guarantee can silently break at the log-shipping layer. `filter_parameters` redacts the value in Rails' `Parameters: { ... }` hash, but a plain-text pipeline (Vector / Logstash / Fluentd with regex parsers) that re-parses the log line and reassembles the URL from its path or query string undoes that redaction downstream.

JSON appenders sidestep this: each line is already structured, every field is its own value, and `filter_parameters` redaction happens before JSON serialization — whatever the aggregator ingests is already filtered. That's the auth-specific reason to insist on JSON in production, not merely "a log aggregator."

`rails_semantic_logger` honors `filter_parameters` for the controller request payload (the `params:` field). URL query strings are filtered separately — by Rails' `Rails::Rack::Logger` middleware (the "Started GET ..." line), since Rails 7.1. Both layers filter before the value reaches an appender; the spec pyramid in `references/specs.md` covers both (an `ActiveSupport::ParameterFilter` unit test for semantic regressions, a SemanticLogger end-to-end test for plumbing regressions).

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

On Resend the skill ships one such rescue out of the gate — `Resend::Error::InvalidRequestError` in `ApplicationMailer`. On Brevo it ships a `Net::SMTPFatalError` rescue narrowed to a rejected recipient (5.1.1 / 5.1.3); sender and authentication failures still raise (see `references/mailer_and_views.md` for both). This project is on Brevo and its `ApplicationMailer` has that rescue. Document the rescue in your project's `CLAUDE.md` (or equivalent) so the rationale doesn't get lost. Don't broaden any existing rescue to swallow more than its specific cause; that hides real bugs.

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

What this skill adds on top, if you keep them in env rather than credentials:

- `RECAPTCHA_SECRET_KEY`
- `RECAPTCHA_SITE_KEY` (public, but easier to keep alongside)
- `SIGNUP_SHARED_SECRET`

Reminders:
- Secrets are not visible to PR builds from forks — fine for deploy, can bite tests.
- A rolling Kamal deploy picks up new env on the next push. To rotate without downtime, update the secret, then trigger a deploy.
- Anything the Dockerfile's precompile step needs must reach the build, not just the runtime container.
