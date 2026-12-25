---
name: rails-authentication
description: The design behind this app's authentication — 3-stage signup (shared-secret gate, then email verify, then password set), signin, password reset, rack-attack throttling, anti-enumeration uniformity, the encrypted `EmailAddress` table with HMAC lookup, and secret_token log filtering. Load before changing anything under the signup / signin / password-reset controllers, `SignupSession`, `Session`, `PasswordReset`, `EmailAddress`, `config/initializers/rack_attack.rb`, or the auth mailers and their specs; when looking up a user by email; when debugging a verify or reset link, a throttled request, or a mail that never arrived; or when asked why the flow is built the way it is. Originally written to scaffold auth on a fresh Rails 8 app, so its build phases read as history here.
---

# Rails 8 Authentication

Build a complete signup → signin → forgot-password authentication stack on a Rails 8 app, with the security and operational gotchas already worked out.

This skill is **opinionated by design**. The shape (3-stage signup with email verification, separate `SignupSession` model, anti-enumeration uniformity, query-string `secret_token` for email links, rack-attack on Solid Cache) is the result of specific incidents and trade-offs documented in the security notes at the bottom. If the user's requirements diverge significantly — OAuth, passwordless, magic links, 2FA, change-password-while-logged-in — say so up front rather than bending the skill out of shape.

## Stack assumptions

If any of these don't match the project, stop and confirm before proceeding:

- Rails 8.x, PostgreSQL, Hotwire (Turbo + Stimulus), RSpec + FactoryBot, WebMock
- Solid Queue (jobs) and Solid Cache (cache + rack-attack store), single-DB setup
- `rails_semantic_logger` for logging — JSON to stdout in production (BetterStack, Datadog, and most log aggregators ingest JSON natively), color to stdout in development
- Brevo for transactional email, over SMTP, sent from `mail.playempire.net` (CLAUDE.md § Authentication)
- letter_opener for development email
- Cloudflare in front of the app (proxy ON for the app subdomain, OFF for `mail.*`)
- Sentry for error tracking (optional — the skill works without it)
- Deployed via GitHub Actions → Kamal
- `rack-attack` and `recaptcha` will be added as gems; `bcrypt` is already on by Rails 8 default

## Checking the assumptions

Three of those assumptions are load-bearing — if one has changed, the
build below is wrong rather than merely styled differently — and each can be
checked in one command:

- **rack-attack's store has to survive a restart.**
  `grep -n cache_store config/environments/production.rb`. Solid Cache is
  Postgres-backed, so bans outlive the container. `:memory_store` drops every
  ban on restart — and so does *no line at all*, which leaves Rails' `:file_store`
  default writing to a container filesystem that is replaced on every deploy.
  Either way auto-banning becomes decoration.
- **Cloudflare has to be in front, with the origin closed.**
  `bin/check-origin-firewall`. Both halves of that are load-bearing, and they
  fail in opposite directions: the middleware without the firewall means
  `CF-Connecting-IP` is attacker-supplied and any throttle is bypassed by
  setting a header, while the firewall without the middleware means every
  throttle keys on Cloudflare's edge addresses and one bot exhausts the limit
  for everybody.
- **There is a browser frontend.**
  `ls app/views/layouts/application.html.erb`. An API-only project has no
  forms and no Turbo, so the entire view layer of the signup, signin and reset
  flows below does not apply.

## In scope

- Three-stage signup: shared-secret gate + reCAPTCHA → email verification link → password set
- Email + password signin with reCAPTCHA, 1-month cookie session
- Forgot/reset password with single-use link, all sessions revoked on reset
- `/.well-known/change-password` redirect to the reset flow, so password managers can find it
- Logout with friendly confirmation page
- Rate limiting + auto-banning via rack-attack, persisted in Solid Cache
- Anti-enumeration uniformity across signup / signin / password reset
- Sessions table tracks `ip_address`, `user_agent`, `last_used_at` (ready for a future Security tab without another migration)
- Cloudflare real-IP middleware so rack-attack and `request.remote_ip` see the user's IP, not the edge
- Optional dev-only `Debug::SessionsController` for inspecting auth state

## Out of scope (intentionally — don't drift)

Account deletion, profile pages, change-email, change-password-while-logged-in (use forgot-password flow), Security-tab session listing UI, issuing API tokens to your own clients, OAuth, 2FA, magic links, passkeys, admin tooling. If the user asks for any of these, treat it as a follow-up feature on top of this skill, not a modification of it.

"Issuing API tokens" out-of-scope is about handing tokens to callers of *your* API. The opposite direction — *verifying* that an inbound webhook really came from the vendor (mail-provider bounce/complaint events, payment events, CI results) — is a different problem with its own patterns; see `references/webhooks.md`. Still an optional follow-up, not part of the default build.

## Design decisions to internalize before writing code

Several design points are easy to get wrong on autopilot. Read these before scaffolding any controller:

- **`User` is always fully valid.** No NULL `password_digest`, no `validations: false` on `has_secure_password`. Mid-signup state lives on a separate `SignupSession` model. The `User` row is created only when the password is set, by **copying** the bcrypted digest across — never call `password=` on `User` in the signup flow (would double-bcrypt).
- **Email lives in a centralized `EmailAddress` table**, not a plaintext `users.email_address` column. `User` holds `email_address_id` (association named `email_address_record` — an association named `email_address` would silently shadow the accessor) and exposes `email_address` as a delegated string getter/setter, so all existing `user.email_address` reads/writes keep working. The address is encrypted at rest; lookup is by a keyed HMAC. Canonicalization (strip + downcase) happens in `EmailAddress.for`. See `references/email_addresses.md`.
- **`EmailAddress.lookup` for gate checks, `EmailAddress.for` for real use.** The load-bearing anti-enumeration rule: any check of "does this address exist / is signin allowed" uses `.lookup` (find-only), so probing the signup/signin/reset forms never creates identity rows. Only committing to a real account (creating a `User`) uses `.for` (find-or-create). The two methods look interchangeable — they aren't.
- **A log line about a recipient names it through `ApplicationMailer#recipients_for_log`**, never by interpolating an address or a vendor's error message (Brevo's quotes the address). It gives the lookup HMAC. See `references/mailer_and_views.md` § `recipients_for_log`.
- **Anti-enumeration is uniform.** The signup "sent" page, the forgot-password "sent" page, and the signin "incorrect" message all leak nothing. Don't add helpful "did you mean to sign in?" branches.
- **GET `/password_reset/edit` is side-effect-free.** Email security scanners (Outlook ATP, Mimecast, Proofpoint, Gmail) prefetch links. Side effects (consume token, destroy sessions) happen on PATCH only, otherwise any stranger can DOS a user just by submitting their email to `/password_reset`.
- **All sessions destroyed on password reset PATCH**, atomically with the password change. Standard correct behavior — if a user is resetting because of compromise, the attacker's session must die.
- **Bearer tokens are named `secret_token` everywhere** (URL param, controller param, mailer arg, `filter_parameters`). Use a query-string param, not a path segment — Rails 7.1+ filters query strings out of the "Started GET ..." log line, but path segments are NOT filtered.
- **Mid-signup gate is a separate cookie** (`signup_session_id`), only consumed by `Signup::PasswordsController`. No other controller honours it.
- **reCAPTCHA on/off is an explicit flag**, not a "is the secret blank?" inference. `config.x.enable_recaptcha = true` in `config/environments/production.rb`; unset everywhere else. The pages load Google's script only when it is on, through `ApplicationController#recaptcha_site_key`. Wrapper returns `true` instantly when the flag is off (no network, no error path); fails closed when it's on (invalid secret → Google returns `success: false`; network error → caught, returns `false`). The boot-time `auth_env.rb` initializer enforces both that the flag is on in production AND that the secret is present, so misconfiguration crashes the deploy, not the first user request.
- **Rate-limit ban persistence requires Solid Cache** (Postgres-backed). `:memory_store` evaporates bans on restart.
- **Cloudflare real-IP fix MUST be at the middleware layer**, not a controller `before_action`. rack-attack runs as Rack middleware before the controller stack, so anything done in a `before_action` is too late.

## Configuration model

Every secret is an environment variable, read with `ENV[...]`; none is in Rails' encrypted credentials. See `references/configuration.md`.

## Reference files — where to find what

Read these on demand. SKILL.md gives the shape and the build order; references hold the actual code and per-area depth.

| File | Covers |
|---|---|
| `references/configuration.md` | The values the auth stack needs and where they live, the boot-time check, CI dummies, reCAPTCHA registration, Brevo + DNS on `mail.playempire.net`, Cloudflare DNS + firewall, the Cloudflare real-IP middleware, log filtering, Sentry recommendations |
| `references/migrations.md` | Generator output adjustments + the new migrations (`email_addresses`, `signup_sessions`, `password_resets`) |
| `references/email_addresses.md` | Centralized encrypted `EmailAddress` identity table: `EmailIdentity` HMAC module, `.for` vs `.lookup` anti-enumeration rule, association-shadowing gotcha, greenfield vs retrofit build order |
| `references/models.md` | `EmailAddress`, `User`, `Session`, `SignupSession`, `PasswordReset`, `Current` — full code |
| `references/controllers.md` | Routes, Authentication concern, the auth-required/optional/forbidden matrix, every controller's full code, reCAPTCHA wrapper service, optional debug endpoint |
| `references/rate_limiting.md` | Full `config/initializers/rack_attack.rb`, Solid Cache wiring, Cloudflare interaction, auto-ban tuning |
| `references/mailer_and_views.md` | `ApplicationMailer` (rescuing only a rejected recipient), `recipients_for_log`, `UserMailer`, view templates list, Stimulus controllers (reCAPTCHA + email validator with validator.js), client-side email gate on the signup form |
| `references/specs.md` | Spec inventory by area, the shared `RecaptchaVerifier` stub footgun, log-filter spec recipe, what each critical spec must assert |
| `references/webhooks.md` | Optional follow-up: *receiving* server-to-server webhooks (authenticating the caller — header token vs. signature verification, unguessable path segment, per-key throttling, defensive consumer jobs), with a Brevo appendix |

## Build checklist

Execute in this order. Run the pre-commit gates between phases — see `rails-testing` § "The CI gates". Brakeman matters in particular for auth: it catches HTTP Verb Confusion (`request.get?` vs `request.get? || request.head?`) and other auth-shaped findings the linter and tests miss.

### Phase A — Generators and infra

1. Add gems to `Gemfile`: `recaptcha`, `dotenv-rails` (for `:development, :test`), `rack-attack`. `bcrypt` is already enabled by Rails 8 default.
2. Set up the dotenv file from the committed example. reCAPTCHA values can be left blank in development — the verifier goes by `config.x.enable_recaptcha`, not by whether a key is present.
3. Add GitHub Actions secrets per `references/configuration.md` § GitHub Actions secrets.
4. Set `config.x.enable_recaptcha = true` in `config/environments/production.rb`. Leave it unset in dev and test; the wrapper short-circuits to `true` and never hits Google.
5. Create `config/initializers/auth_env.rb` — boot-time check that required values exist in production AND that `config.x.enable_recaptcha` is on. It returns early while `SECRET_KEY_BASE_DUMMY` is set, so Docker's `assets:precompile` doesn't crash. This is the only initializer that enforces production prerequisites; there's no separate `recaptcha.rb` initializer.
6. Create `config/initializers/filter_parameter_logging.rb` (or extend the existing one) to add `:secret_token`, `:password`, `:password_confirmation`, and keep `:email`. **Do this BEFORE adding controllers** — easy to forget once auth is working and bearer tokens are already in the logs.
7. Generate `EMAIL_HMAC_KEY` (`SecureRandom.hex(32)`), the key for `EmailIdentity.hmac`, and the three Active Record encryption keys (`bin/rails db:encryption:init`). Add them to the `auth_env.rb` boot-time check.
8. Run `rails generate authentication`. This produces `User`, `Session`, `SessionsController`, `PasswordsController`, and the `Authentication` concern. You will replace some of these.
9. Adjust generated migrations and add new ones per `references/migrations.md` — including the `email_addresses` table, and swapping the generated `users.email_address` string column for a `null: false`, **unique** `email_address_id` FK.
10. `rails db:migrate`.

### Phase B — Models

Implement `EmailAddress` + the `EmailIdentity` module (`references/email_addresses.md`), then `User`, `Session`, `SignupSession`, `PasswordReset`, and `Current` per `references/models.md`. `User` names its association `email_address_record` and delegates a public `email_address` string accessor — read `references/email_addresses.md` first, the association-shadowing gotcha and the `.for`/`.lookup` split are easy to get wrong. Write model specs alongside (factory-driven, covering token roundtrip, active scopes, `PasswordReset#consume!`, expiry, the expired-signup purge job, password-digest copy semantics, and `EmailAddress.for`/`.lookup` create-vs-find behavior).

### Phase C — Authentication concern + ApplicationController

Replace the generator's `Authentication` concern per `references/controllers.md` § Authentication concern. Includes `redirect_if_authenticated` (the symmetric counterpart to `allow_unauthenticated_access`), throttled `last_used_at` updates, `return_to_after_authenticating` saved only for a GET or HEAD page load (not a JSON fetch or a Turbo frame load), and the 1-month signed cookie. Confirm the mailer host options for dev/prod/test per `references/configuration.md` § Action Mailer config.

### Phase D — Signup

Routes (`/signup` scope with `new`, `create`, `verify`, `password`), `Signup::SignupController`, `Signup::PasswordsController`, the reCAPTCHA wrapper service, the verify-email mailer + views, and the four signup view templates. Stimulus controllers: `recaptcha_controller.js` and `email_validator_controller.js` (validator.js loaded from a versioned CDN URL with a real SRI hash — see `references/mailer_and_views.md`). Update homepage / nav links to point at `signup_new_path`.

Required specs in this phase: happy path, bad secret, bad captcha, anti-enumeration sameness, expired/replayed verify token, race-on-duplicate, **log-filter spec for `/signup/verify?secret_token=abc123`** asserting `[FILTERED]` is in both the "Started GET" line and the "Parameters:" line.

### Phase E — Signin / logout

Replace the generator's `SessionsController` per `references/controllers.md`. Add the `destroyed` action and `/logout` (GET) route. Confirm the session cookie is `permanent` with `expires: 1.month.from_now`. Update homepage links to `new_session_path`.

### Phase F — Forgot / reset password

`PasswordResetsController`, the reset-password mailer + views, the four password-reset templates. Confirm GET `/password_reset/edit` is side-effect-free. Confirm PATCH destroys ALL of the user's existing sessions before creating a new one. Add the 3-day per-email cooldown via `last_password_reset_sent_at`. Log-filter spec for `/password_reset/edit?secret_token=...` mirroring Phase D.

Add the `/.well-known/change-password` route per `references/controllers.md` § "/.well-known/change-password" — a one-line redirect to `/password_reset/new`, no controller needed. Spec asserts a 302 (not Rails' default 301) to `/password_reset/new`.

### Phase G — Rate limiting + 429 page

Replace `config/initializers/rack_attack.rb` per `references/rate_limiting.md`. Add `ErrorsController#rate_limited` and its view. Verify Solid Cache is the rack-attack store so bans persist across restarts. Specs for signin/signup throttling and the 429 redirect.

**Pre-flight before Phase G:** Solid Queue and Solid Cache must actually be running, otherwise auth emails queue silently and rate-limit bans evaporate. Two specific gotchas worth verifying:
- `solid_queue.connects_to` and `solid_cache.connects_to` (for single-DB setups) MUST live in `config/application.rb`, not `config/environments/production.rb`. The gem default loads after environment config and silently re-overrides.
- For Solid Queue inside Puma (most projects), `SOLID_QUEUE_IN_PUMA=true` must be set in `config/deploy.yml` `env.clear`. `config/puma.rb` gates `plugin :solid_queue` on this var.

### Phase H — Cloudflare real-IP

Add the `CloudflareRealIp` middleware per `references/configuration.md` § Cloudflare. Inserted **before `ActionDispatch::RemoteIp`**. Spec asserts the middleware order and rewrite behavior. Without this, rack-attack throttles on Cloudflare's edge IP — a single bot exhausts the throttle for everyone.

### Phase I — Optional dev-only debug endpoint

Add `Debug::SessionsController` per `references/controllers.md` § Debug endpoint. Returns JSON with auth/session/request metadata for manual testing. Mounted in production but gated by a Flipper flag (or equivalent); in development gated by `request.local?`. Never returns cookie values, password digest, or session token — only presence/metadata.

### Phase J — Manual smoke tests in development

- Complete the full signup flow, observe emails in letter_opener.
- Forgot/reset, then load the app in a second browser; the original session should be redirected to signin.
- Trigger rate limit by spamming `POST /session`; confirm the friendly 429 page.
- Click a verify-email link, then click it again within 24 h after the password is set — second click errors (the `SignupSession` was deleted when the account was created).
- Tail server output during a real signup; confirm `secret_token=[FILTERED]` in both "Started GET" and "Parameters:".

### Phase K — Production readiness

- Every required value present in GitHub Actions secrets.
- Mail provider's domain verified (SPF, DKIM, DMARC records live, Cloudflare proxy OFF for `mail.*`). Every From address the app uses must be at a domain authenticated with the provider.
- Cloudflare DNS: app subdomain proxied (orange cloud), firewall on the app server restricting ports 80 + 443 to Cloudflare's published ranges.
- Deploy via Kamal (GHA-driven). After deploy, hit a verify URL on production and confirm the bearer token is filtered in production logs (different log path than local Rails logger).
- Real signup email to your own address, full flow on the production URL.

### Phase L — Tell the human what is left to do

The build is not finished when the specs are green. Everything in this phase
is something only the project owner can do, and they were not in the session:
they cannot see which secrets the build invented, which of them are still
placeholders, or which flag is now sitting off in production. End by writing
that out. The material is already in the reference files — link to it rather
than restating it.

**1. Every value the build introduced, named, and grouped by what the human
has to do about it.** The full list with notes is `references/configuration.md`
§ "Required configuration values"; what makes this message useful is the
grouping, because the three groups need three different actions:

| Kind | Values | What the human does |
|---|---|---|
| They pick it | `SIGNUP_SHARED_SECRET` | Choose a word memorable to them, paste it in. |
| A vendor issues it | `RECAPTCHA_SITE_KEY`, `RECAPTCHA_SECRET_KEY`, `BREVO_SMTP_KEY` | Register and copy — see `references/configuration.md` § "reCAPTCHA v3 setup" and § "Mail: Brevo, and DNS". |
| It is generated | `EMAIL_HMAC_KEY`, the three `ACTIVE_RECORD_ENCRYPTION_*` keys | Run `bin/rails db:encryption:init`, and `SecureRandom.hex(32)` for the HMAC key. |

Say explicitly that generating takes seconds, needs no database and no
production access — otherwise it reads like a task that has to wait for the
server to exist. Print the command for them to run; do not run it yourself,
because your output is a permanent record and a key that appears in it has to
be treated as disclosed. See `rails-secrets`'s `references/threat-model.md`
§ "Generate keys locally".

Flag `EMAIL_HMAC_KEY` separately: changing it later orphans every existing
lookup row, so it is the one value in the list that cannot be rotated casually.

**2. Where each one goes, and how they can check it arrived.** Production
secrets belong to the repository's `production` *environment*, not the
repository-wide secrets page — the two are separate stores, and a name in one
is not readable from the other. That is checkable from a terminal, which beats
reading a settings page:

```bash
gh secret list                      # repository tier — expected to be empty
gh secret list --env production     # what the deploy job actually reads
```

A production value also has to be wired through `.github/workflows/ci.yml` and
`config/deploy.yml` before it reaches the container; the four places are listed
in `deploy-and-verify`'s `references/secrets-in-production.md` § "Adding a new prod env var or secret". For the local
copy, `bin/secrets check NAME` distinguishes absent from present-but-empty,
which `ENV.fetch` does not.

**3. Confirmation — not assumption — that CI has a dummy for every new
required value.** See § "Every new required value has to reach three places"
in `references/configuration.md`, which has the two commands that reproduce
CI's environment locally and the reason `env -u` is not one of them:

```bash
SIGNUP_SHARED_SECRET=dummy EMAIL_HMAC_KEY=dummy bundle exec rspec
```

Report what you ran and what came back. "The dummies are in `ci.yml`" is a
weaker claim than "the suite is green against dummy values", and only the
second one tells the human the build will survive a clean checkout.

**4. Any flag the build introduced, with its default state and how to change
it.** For the debug endpoint that is `:debug_session`, off by default because
an uncreated Flipper feature returns `false`, and turned on for one person at
a time — the command is in `references/controllers.md` § "Debug endpoint".
A flag nobody is told about is a flag nobody turns off.

**5. Which Phase K items are still outstanding and are theirs.** Domain
verification, the DNS records, the Cloudflare firewall, and the real signup
from a real address cannot be done from here. Name them as remaining work
rather than leaving them implied by an unticked list.

## Security and design recap

Every item below is a decision the skill makes deliberately. Read once before scaffolding; come back to this list if you're tempted to "simplify" something.

- **Password minimum 8 chars.** Even with bcrypt's work factor, 4-char passwords crack offline in milliseconds; 8 pushes a single password into days/weeks. Adjust upward freely; downward needs justification.
- **`User` always fully valid** → a `User` pointing at an `EmailAddress` truthfully means "real account." Existence checks go through `EmailAddress.lookup(email)&.users&.exists?`, not a column query.
- **Email is centralized in `EmailAddress`** (encrypted address, keyed-HMAC lookup, verify/disable state in one place). `User` delegates a string `email_address` accessor over the association so callers are unchanged. `.lookup` (find-only) for gates, `.for` (find-or-create) only when creating a real account. See `references/email_addresses.md`.
- **Race on duplicate signups** is handled by the unique indexes on `email_addresses.hmac` and `users.email_address_id`, plus a rescue in `Signup::PasswordsController#create` of `ActiveRecord::RecordNotUnique` and of the `RecordInvalid` that `User`'s uniqueness validation raises when the account is already there. Friendly redirect to `/signin`.
- **Single-use tokens** for both verify and reset. The SignupSession is deleted at step 3 (not step 2) so a user can re-click their email link if they lose the `signup_session_id` cookie.
- **A signup address is plain text until the account exists, then deleted.** `SignupSession` has an unencrypted `email_address` column, so signup attempts never create identity rows. Creating the account deletes every `SignupSession` for that address; `PurgeExpiredSignupSessionsJob` deletes abandoned ones hourly, so none outlives about 25 hours. See `references/models.md` § "Removing signup sessions".
- **No log line carries an address.** Request params are filtered by `:email`, and mailer errors log the HMAC. A webhook job, if one is added, must not log its arguments.
- **`secret_token` in query string + `filter_parameters`.** Anyone with read access to logs (Sentry breadcrumbs, kamal-proxy access logs, your log aggregator) could otherwise replay verify or reset URLs within 24 h.
- **Mail jobs don't log their arguments.** The verify and reset mails are queued with the raw token as an argument, and Active Job logs arguments at info level; `filter_parameters` doesn't reach them. `ActionMailer::MailDeliveryJob.log_arguments = false` keeps the token out (`references/configuration.md` § "Mail jobs carry the raw token").
  <!-- forty-dollar-claim: config/**/*.rb has /MailDeliveryJob\.log_arguments\s*=\s*false/ when app/mailers/user_mailer.rb exists -->
- **Click-tracking is a separate control surface from your logs.** The query-string + `filter_parameters` treatment protects the token in systems *you* control. It does not stop a transactional-email provider that rewrites outbound links for click-tracking from independently capturing the full URL — token included — in its own redirect infrastructure. Before wiring up a provider, check whether click-tracking has a per-account or per-template opt-out and note it either way (Brevo has **no** opt-out for SMTP-relay transactional email). With the skill's single-use, short-lived tokens (~1 h verify / 24 h reset) the exploit window is narrow, so this is "know your threat model now includes a sub-processor," not a launch blocker — but don't treat the query-string + filter_parameters handling as a complete mitigation.
- **reCAPTCHA gate is an explicit flag** (`config.x.enable_recaptcha`), not an inference from credential presence. On in production, off everywhere else. Fails closed when on (invalid secret → Google says no; network error → caught, returns false). Misconfiguration is caught at boot by `auth_env.rb`, not at first verify.
- **GET `/password_reset/edit` is side-effect-free.** Email scanners prefetch. Side effects only on PATCH.
- **All sessions destroyed on password reset PATCH**, atomically with the password change.
- **Mid-signup gate via separate cookie**, scoped to one controller. No piggybacking on the regular session.
- **Rate-limit ban persistence requires Solid Cache** (or another durable cache store), not `:memory_store`.
- **Forgot-password 3-day per-email cooldown is enforced in the controller**, NOT in rack-attack. rack-attack throttles by IP; the cooldown protects a legitimate user from email-bombing by an attacker on a rotating IP pool.
- **CSRF stays on.** Don't disable `protect_from_forgery`.
- **`secure_compare` for the shared signup secret** even though stakes are low — costs nothing, right reflex.
- **Don't double-bcrypt.** `password=` on `SignupSession` (which bcrypts), then copy `password_digest` directly to `User.create!` — never `password=` on `User`. Verifying this in specs prevents a future refactor from reintroducing it.
- **HTTP Verb Confusion** (`request.get?` vs `request.head?`) only shows up under Brakeman, which is why it's part of the three-gates CI loop. The Authentication concern's `page_load?` checks `request.get? || request.head?` precisely because of this.
- **Cloudflare real-IP must be at the middleware layer.** Anything in a `before_action` is too late; rack-attack already ran.

## What "done" looks like

When all phases are green, you have:
- A working signup → email verify → password → signin → forgot-password → reset flow in dev with letter_opener.
- A green `bundle exec rspec` (target ≥ 90% line coverage on auth code), `bin/rubocop`, `bin/brakeman`.
- Bearer tokens filtered out of logs (verified by spec, then verified live in prod).
- A friendly 429 page when rate-limited.
- Real signup email delivered through the mail provider on a real domain in prod.
- The `mail.<domain>` subdomain has SPF/DKIM/DMARC, Cloudflare proxy off.
- The app server's port 443 is firewalled to Cloudflare's IP ranges, and `CloudflareRealIp` is the first middleware so rack-attack sees the real client IP. `bin/check-origin-firewall` confirms both halves; without them the throttles below still run but stop protecting anything.
- A written handoff (Phase L) naming every secret the build introduced, which of them are still placeholders, and what only the project owner can finish.
