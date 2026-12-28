# Specs

For the CI gates (rspec / rubocop / brakeman, plus database_consistency), factory conventions, WebMock defaults, and ordering-flake debugging, see the `rails-testing` skill. This file only covers the auth-specific spec content.

## Auth-specific Brakeman finding

**HTTP Verb Confusion** — Rails routes HEAD identically to GET, but `request.get?` returns false for HEAD. The narrower form is flagged. The Authentication concern's `page_load?` also checks `request.head?` because of this. Treat any Brakeman warning above informational as a failing build.

## `RecaptchaVerifier` in specs

The wrapper short-circuits to `true` when `Rails.application.config.x.enable_recaptcha` is not `true` (the default in dev and test — see `references/controllers.md` § reCAPTCHA wrapper). The check is `== true` explicitly — in Rails 8, `config.x` auto-vivifies unset keys as empty `OrderedOptions` objects (truthy), so a bare truthiness check would always proceed to verify. So happy-path request specs need no stubbing: the form posts go through, the wrapper returns true, the controller proceeds. Don't add a global "stub `verify` to true" before-block — the wrapper already handles that.

For the bad-captcha branch, stub the wrapper to `false` only in the specific context:

```ruby
context "with reCAPTCHA failure" do
  before { allow(RecaptchaVerifier).to receive(:verify).and_return(false) }

  it "re-renders the form with a captcha error" do
    # ...
  end
end
```

If a project deliberately enables captcha in test (e.g. an integration test that exercises the actual captcha plumbing), that test should stub the underlying `Recaptcha.verify_via_api_call` rather than the wrapper, so the gate-on path actually runs. Most projects don't need this.

`spec/requests/recaptcha_script_spec.rb` covers the pages, with the flag off and on, and the form as `create` re-renders it.

Its re-rendered-form example fails if the site key is set only in the `new` action.

The wrapper's own unit specs should cover both states of the flag explicitly:

- Flag off → returns `true` regardless of token (no network call). In the spec, use an `around` block that sets the flag to `false` explicitly — don't rely on the unset default, because Rails 8's `config.x` auto-vivifies unset keys as truthy `OrderedOptions` objects. The `ensure` should reset to `nil`.
- Flag on, blank token → returns `false`
- Flag on, valid response from Google → returns `true`. Use a WebMock `stub_request` for the Google endpoint rather than stubbing `verify_via_api_call` — exercises the gem's response parsing path.
- Flag on, `success: false` from Google → returns `false`. Same: stub the HTTP response body with `{ "success" => false }`.
- Flag on, nil/blank secret → returns `false`. Stub the HTTP response to `{ "success" => false, "error-codes" => ["invalid-input-secret"] }` — what Google actually returns. Don't rely on WebMock blocking the call: `WebMock::NetConnectNotAllowedError` inherits from `Exception`, not `StandardError`, so the `rescue StandardError` in the verifier won't catch it.
- Flag on, `Net::OpenTimeout` raised → returns `false` (rescued). Stub `verify_via_api_call` to raise `Net::OpenTimeout` — a genuine `StandardError` subclass. Don't test this path by disabling WebMock stubs; `WebMock::NetConnectNotAllowedError < Exception` bypasses the rescue.
- Flag on, Sentry capture invoked when defined (stub `Sentry`)

---

## Inventory by area

### Models

**EmailAddress**
- `EmailAddress.for(email)` creates exactly one row per canonicalized address; a second call with different case/whitespace (`" X@Y.com "`) returns the **same** row, not a duplicate
- `EmailAddress.for` returns the row another request created first. This fails if `hmac` gains a uniqueness validation, which raises before the index does.
- `EmailAddress.lookup(email)` finds an existing row without creating one, and returns `nil` for an unknown address (proves gate checks don't populate the table)
- `address` round-trips through Rails `encrypts` (stored ciphertext ≠ plaintext; `.address` decrypts)
- `verify!` / `disable!(reason:)` / `reenable!` flip the timestamps and are idempotent (second call is a no-op)

**User**
- `user.email_address = " X@Y.com "` round-trips to `"x@y.com"` through the delegate (canonicalization happens in `EmailAddress.for`)
- two Users can't point at the same `EmailAddress`: `validates :email_address_id, uniqueness: true` fails with "Email address has already been taken", and the unique index on `email_address_id` raises `RecordNotUnique` under a true race
- blank email → invalid (`belongs_to :email_address_record` is required by default)
- password length validation (≥ 8 when assigned)
- `authenticate(password)` returns the user on match, false on mismatch
- `password_digest` cannot be nil (NOT NULL + has_secure_password presence)

**SignupSession**
- `before_validation` populates `raw_token`, `token_digest`, `expires_at`
- `find_active_by_token(token)` returns the row for a valid token
- expired token → not returned
- `PurgeExpiredSignupSessionsJob` deletes expired rows and leaves active ones
- `password=` (from `has_secure_password validations: false`) sets `password_digest` (proves the integration works without the validations firing)
- `email_address` is normalized

**PasswordReset**
- Token roundtrip, active scope, expiry exclusion as for SignupSession, plus `consume!` flips `consumed_at` and the row stops matching `active` (a PasswordReset is marked used, not deleted)

### Request specs — `Signup::SignupController`

- `GET /signup/new` renders the form
- `POST /signup` with bad secret → re-renders, no email sent, no SignupSession created, status `:unprocessable_content`
- `POST /signup` with bad captcha → same shape, no email sent, no SignupSession created
- `POST /signup` with new email → SignupSession created, email enqueued, `redirect_to(signup_sent_path)`
- `POST /signup` with already-registered email → no SignupSession created, no email enqueued, **same `redirect_to(signup_sent_path)`** (anti-enumeration — explicit assertion). `create` redirects rather than rendering because `/signup/new` is a top-level Turbo form; assert `response` redirects, not body content.
- `POST /signup` with garbage email (`a@b.c`) → still `redirect_to(signup_sent_path)`, no email enqueued
- `POST /signup` with a **disabled** `EmailAddress` → no SignupSession created, no email enqueued, same `redirect_to(signup_sent_path)` (gate no-ops via `EmailAddress.lookup(...).disabled?`)
- `POST /signup` with an unknown email does **not** create an `EmailAddress` row (the gate uses `.lookup`, not `.for`) — assert `EmailAddress.count` is unchanged
- `GET /signup/sent` → renders the "check your email" page (this is where the body-content assertion lives now that `create` redirects)
- `GET /signup/verify` with valid token → cookie set, redirects to `/signup/password`, **SignupSession still exists** (assert)
- `GET /signup/verify` with expired token → renders error
- `GET /signup/verify` after the account was created (row deleted) → renders error
- `GET /signup/verify` is replay-safe pre-step-3: a second click before the account exists works fine
- **Auth-forbidden behavior**: when already signed in, GET `/signup/new`, POST `/signup`, GET `/signup/verify`, GET/POST `/signup/password` all return 302 → root

### Request specs — `Signup::PasswordsController`

- `GET /signup/password` without cookie → redirects to `/session/new`
- `GET /signup/password` with stale/expired cookie → redirects to `/session/new`
- `POST /signup/password` with mismatched passwords → re-renders with error, no User created, no Session created
- `POST /signup/password` with < 8-char password → re-renders with error, no User created
- `POST /signup/password` with valid password → User created, **no `SignupSession` left for that address** (create a second, parallel one for the same address first and assert both are gone; another address's row survives), session cookie set, signup_session_id cookie cleared, redirect
- `POST /signup/password` while a User with the same email was created concurrently → `ActiveRecord::RecordNotUnique` → friendly redirect to `/session/new`. **Implementation note:** you cannot trigger the real DB constraint in a synchronous test, because the uniqueness validation on `User` looks first. Stub `User.create!` to raise `ActiveRecord::RecordNotUnique` directly and explain in the comment why the stub is necessary.
- `POST /signup/password` while a User with the same email already exists → `ActiveRecord::RecordInvalid` from the validation → the same redirect. Needs no stub: create the User first.
- **Crucial integrity check**: after successful signup, `EmailAddress.lookup(email).users.first.authenticate(submitted_pw)` returns the user (proves the digest copy didn't double-bcrypt, and that the `User` was wired to the `EmailAddress`)
- **Cookie-scope check**: a request to any non-`Signup::PasswordsController` URL with only the `signup_session_id` cookie set (no `session_id`) still redirects to `/session/new`. The mid-signup cookie must never grant access to the rest of the app. One spec covers the principle; doesn't need to be repeated per controller.

  ```ruby
  it "signup_session_id cookie does not authorize other controllers" do
    ss = FactoryBot.create(:signup_session, password: "passwordnjR5ywKTD9IX")
    cookies.signed[:signup_session_id] = ss.id
    get widgets_path                  # any auth-required endpoint
    expect(response).to redirect_to(new_session_path)
  end
  ```

### Request specs — `SessionsController`

- `GET /session/new` renders the form
- `POST /session` with valid creds → session created, cookie set, redirect to root or `return_to_after_authenticating`
- A signed-out page load is where `POST /session` lands afterwards; a signed-out JSON fetch or Turbo frame load is not, and doesn't replace an earlier page load (the address is saved only by `page_load?` in the Authentication concern)
- `POST /session` is case-insensitive for email
- `POST /session` with bad creds → re-renders, generic message, no session created
- `POST /session` with unknown email → same generic message (anti-enumeration), and no `EmailAddress` row created (lookup, not `.for`)
- `POST /session` with a **disabled** `EmailAddress` (correct password) → same generic message, no session created
- `POST /session` with bad captcha → re-renders with captcha error
- `DELETE /session` → session destroyed, cookie cleared, redirects to `/logout`
- `GET /logout` renders the friendly destroyed page (works signed-out too)
- `GET /logout` while authenticated → terminates the session and clears the cookie (direct navigation / bookmark case)
- **Auth-forbidden**: `GET /session/new` and `POST /session` 302 → root when already signed in

### Request specs — `PasswordResetsController`

- `POST /password_reset` with unknown email → no email enqueued, `redirect_to(sent_password_reset_path)`
- `POST /password_reset` with known email → email enqueued, `last_password_reset_sent_at` updated, `redirect_to(sent_password_reset_path)`
- `POST /password_reset` with known email cooled-down (< 3 days) → no email enqueued, **same `redirect_to(sent_password_reset_path)`**
- `POST /password_reset` with bad captcha → no email enqueued, `redirect_to(sent_password_reset_path)` (anti-enumeration even on captcha failure). Like signup, `create` redirects (top-level Turbo form) — assert the redirect, not body content.
- `POST /password_reset` with a **disabled** `EmailAddress` → no email enqueued, same `redirect_to(sent_password_reset_path)`
- `GET /password_reset/sent` → renders the "check your email" page (body-content assertion lives here now that `create` redirects)
- `GET /password_reset/edit` with valid token → renders form, **does NOT consume** the token (assert by re-loading and reusing)
- `GET /password_reset/edit` with expired/consumed token → renders error
- **GET edit is side-effect-free**: after a GET, the user's sessions still exist, `consumed_at` is still nil, `password_digest` unchanged. This is the spec that catches a future "tidying" refactor that adds a side effect.
- `PATCH /password_reset` with valid token + valid password → password changed, **all existing sessions destroyed**, token consumed, new session created
- `PATCH /password_reset` with bad password → re-renders, token NOT consumed
- `PATCH /password_reset` with expired/consumed token → renders error

### Request spec — `/.well-known/change-password`

- `GET /.well-known/change-password` → redirects to `/password_reset/new` with status **302**, not Rails' `redirect` default of 301. A password manager treats a 301 as "cache this forever," so a wrong status here is a regression that never surfaces in the browser you're testing with.

### Rate limiting (tagged `:rack_attack` — see `references/rate_limiting.md` § Specs)

- 6 × `POST /session` from the same IP → 6th gets a 302 to `/rate_limited`
- 4 × `POST /signup` from the same IP within an hour → 4th gets throttled
- `AUTO_BAN[:maxretry]` throttled requests → an ordinary request gets 403 until `bantime` has passed
- A throttled address loads `/rate_limited` more than `AUTO_BAN[:maxretry]` times → 429 each time, no redirect, and no ban afterwards
- A throttled `GET /signup/verify?secret_token=...` is logged by path only, without the token

### Log filtering — non-negotiable

The whole point of the `secret_token` naming convention is that `filter_parameters` redacts it from request logs before they reach an appender. A spec must verify this end-to-end so a future config refactor that drops the entry fails loudly.

The spec assumes `rails_semantic_logger` is in use (per `references/configuration.md` § Logging). If you've adopted a different logger backend, the third describe block — the integration test — needs adjusting to attach a StringIO sink to whatever your logger uses; the first two blocks are backend-independent. **Either way, the secret_token assertion is mandatory** — without an end-to-end check, a logger reconfiguration can silently start leaking bearer tokens.

It has three layers, cheap to expensive.

`spec/requests/log_filtering_spec.rb` is the lasting copy: the configured names, what `ParameterFilter` does with them, and the log lines two real requests write.

Why three layers:

- **Failure messages get specific.** A trimmed filter list fails at layer 1 with "expected `[…]` to include `:secret_token`" — you know exactly what broke. A redaction regression at the `ParameterFilter` level fails at layer 2 with the actual filter input/output diff. A log-pipeline plumbing bug fails at layer 3. With a single integration spec, every regression looks like "didn't see `[FILTERED]` in output" and you're back to printf debugging.
- **The negative case at layer 2 catches over-broad filters.** Adding `:token` to filter_parameters will redact `:session_token`, `:api_token`, etc. The "does not redact unrelated params" assertion catches that the moment it ships.
- **Layer 3 doesn't lie under SemanticLogger.** Naive "swap `Rails.logger` to a StringIO" patterns silently fail when SemanticLogger's async appender chain is in play (the swap doesn't intercept the chain), and they miss the "Started GET" line entirely (the middleware that writes it captures the logger reference at boot, before any test swap). Attaching an additional appender + calling `flush` avoids both traps.

### `RecaptchaVerifier` specs

(Already enumerated in § `RecaptchaVerifier` in specs above — flag-off shortcut, flag-on blank token, flag-on success, flag-on `success: false`, flag-on network error, Sentry capture.)

### Mailer specs

- `verify_email`: from / to / subject correct; HTML body contains the URL with the raw `secret_token` query param
- `reset_password`: same shape
- Subjects don't leak account state (no "Welcome back" vs "Welcome" branching)
- `ApplicationMailer` rescues a `Net::SMTPFatalError` naming 5.1.1 or 5.1.3, logging the recipient's HMAC and not the address, and re-raises 5.1.8, any other fatal reply, `Net::SMTPAuthenticationError` and `Net::SMTPSyntaxError` — see `references/mailer_and_views.md` § "Rescue only a rejected recipient"
- ApplicationMailer does NOT rescue other StandardErrors (so real failures still reach Sentry)

### Cloudflare middleware

- Adopts `HTTP_CF_CONNECTING_IP` into both `REMOTE_ADDR` and X-Forwarded-For when the last forwarded hop is a Cloudflare address, including behind Thruster's private hop (`"<edge>, 172.18.0.5"`)
- Refuses the header when the connection didn't come from Cloudflare, including a chain forged to end in a Cloudflare range
- Ignores an empty or non-IP `HTTP_CF_CONNECTING_IP` header
- Drops client-supplied `Forwarded` and `Client-Ip` headers
- Through a real `ActionDispatch::RemoteIp`, `remote_ip` is the `CF-Connecting-IP` address even with spoofed `Forwarded` and `Client-Ip` headers
- Stack order assertion: `CloudflareRealIp` is before `ActionDispatch::RemoteIp` in the middleware list

Use documentation addresses (203.0.113.0/24, 198.51.100.0/24) for clients, never real ones. The full spec is `rails-stack` `references/cloudflare_real_ip_spec.rb`.

---

## System specs that sign in or sign up

Once auth exists, system specs type credentials into real forms in headless Chrome. Chrome checks each submitted pair against Google's breach list, and common test pairs (`user2@example.com` / `password`) are on it. After one is submitted, Chrome opens an invisible "Change your password" dialog that makes the tab ignore all input, in that example or, if it ends quickly, the next one. Two settings keep this away, and a project should have both:

- The driver turns off the check. `spec/support/capybara.rb` sets:

  ```ruby
  options.add_preference("profile.password_manager_leak_detection", false)
  ```

  This covers every spec, including one that types a weak password on purpose, such as a signup spec checking the "too short" error.
- The user factory and `sign_in_with_form` use credentials in no breach list: `userajqvxmcroxvu#{n}@example.com` / `passwordnjR5ywKTD9IX` (`rails-testing` skill, `references/factories.md`). This covers a browser started without the driver's preference.

The symptoms, the full driver block and the two sign-in helpers are in the `rails-turbo` skill's `references/system-specs.md`.

---

## What "good coverage" looks like

Aim for:

- ≥ 90% line coverage on auth-related files (controllers, models, services, middleware) via SimpleCov
- All anti-enumeration sameness assertions explicit (don't trust "it just happens to render the same template")
- The log-filter spec passing on every CI run
- Brakeman zero-warning
- Rate-limiting tagged specs that you can run on demand without slowing the unit test suite

The ones that catch the most regressions in practice: anti-enumeration uniformity, the GET-is-side-effect-free assertion on `/password_reset/edit`, the "all sessions destroyed on PATCH" assertion, and the log-filter spec. Drop nothing from that list.
