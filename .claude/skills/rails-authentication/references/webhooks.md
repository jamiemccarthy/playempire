# Receiving server-to-server webhooks

Optional follow-up, not part of the default build. If the project needs to *receive* webhooks from a vendor — a mail provider posting bounce/complaint events, a payment provider posting charge events, a CI service posting build results — these are the patterns to use. This is the inverse of issuing API tokens to your own clients (which stays out of scope): here you're **verifying that an inbound request really came from the vendor**, and both ends are machines, which changes the right approach versus the user-facing email links the rest of the skill covers.

Rules 2–4 (path hardening, throttling, defensive consumer jobs) are provider-agnostic — they hold for any inbound webhook. Rule 1 (how you *authenticate* the call) is the part that varies by provider, so read it as "pick the mechanism the vendor offers," not "always use a header token." Brevo is the worked example here: this project sends through it, and its webhook API has sharp edges worth writing down. Everything Brevo-specific is kept to the appendix.

The controller does no business logic: it authenticates, enqueues a job with the raw permitted params, and returns immediately. All the real work happens in a defensively-written job (Rule 4).

## Rule 1 — authenticate every call; the mechanism is provider-specific

Whatever the mechanism, it must be constant-time (`ActiveSupport::SecurityUtils.secure_compare`) and it must never live in the URL — a webhook has no human clicking a link, so there's no reason to put a secret in the path or query string the way user-facing email links must. Providers offer one of two schemes:

**(a) A shared secret you configure — a custom request header.** Available when the provider lets you attach arbitrary headers at webhook-registration time (Brevo does — see the appendix). You generate the secret, store it, and compare:

```ruby
def authenticate_header_token!
  expected = ENV["VENDOR_WEBHOOK_TOKEN"]
  provided = request.headers["X-Vendor-Webhook-Token"].to_s
  head :unauthorized unless ActiveSupport::SecurityUtils.secure_compare(provided, expected)
end
```

Headers never appear in the `Started POST ...` log line, so this needs zero `filter_parameters` configuration. The vendor stores the header at registration time and replays it on every call, so it's set once, not passed per request.

**(b) A provider-generated signature you verify.** The more common scheme among major providers — Stripe (`Stripe-Signature`), GitHub (`X-Hub-Signature-256`), and AWS SES (delivered via SNS, which signs each message) all work this way. You don't set a header; the provider signs the raw request body with a secret (HMAC) or a private key (asymmetric), and you recompute/verify against the **raw** body:

```ruby
def authenticate_signature!
  secret   = ENV["VENDOR_SIGNING_SECRET"]
  expected = OpenSSL::HMAC.hexdigest("SHA256", secret, request.raw_post)
  provided = request.headers["X-Vendor-Signature"].to_s
  head :unauthorized unless ActiveSupport::SecurityUtils.secure_compare(provided, expected)
end
```

Two things this scheme needs that the header-token one doesn't: you must read `request.raw_post` **before** Rails parses/round-trips the body (re-serializing JSON changes the bytes and breaks the signature), and for asymmetric signers (SNS) you verify against the provider's published certificate rather than a shared secret — follow the provider's SDK/verification recipe rather than hand-rolling it. Prefer this scheme when the provider offers it: it authenticates the sender *and* proves the payload wasn't altered in transit, which a static header token does not.

## Rule 2 — add an unguessable path segment as defense in depth

A vendor-conventional path (`/webhooks/stripe`, `/webhooks/brevo`) is exactly what internet-wide scanners probe. Even with a correct token check, each probe still costs a request/response cycle and a worker thread before it's rejected; enough volume against a guessable path can starve workers and make *legitimate* vendor calls time out (most vendors retry a limited number of times, then drop the event permanently).

Put a fixed, unguessable literal segment in the path in addition to the header check:

```ruby
post "/webhooks/8f3c.../brevo", to: "webhooks/brevo#create"
```

This is defense in depth, not the auth boundary — the Rule 1 check (header token or signature) stays the real gate. That distinction determines where the UUID lives:

- **It is not a Rails credential.** Leaking it only reveals that the route exists; an attacker still can't pass the Rule 1 auth check. Credential storage + a rotation ceremony is overkill for what it protects.
- **It's a literal string, generated once with `SecureRandom.uuid`, committed directly in `routes.rb`.** Its exposure in logs/git is an accepted, low-stakes outcome precisely because it grants nothing on its own.

**`routes.rb` executes during `assets:precompile`**, which runs without a real master key (same as the `SECRET_KEY_BASE_DUMMY` constraint on `auth_env.rb`). Don't reach for a credential inside `Rails.application.routes.draw do ... end` to make this segment "properly" secret-managed — a credential read there returns `nil` (or crashes the Docker build). A literal is the whole point: the real secret lives in the Rule 1 check, so the path only ever needs a plain string.

## Rule 3 — rack-attack throttles are per-key, not global to a path

A `throttle("webhook/ip", ...) { |r| r.ip if ... }` gives every IP its own independent counter. A flood from one attacker IP fills *that IP's* bucket (and triggers its own auto-ban) — it cannot exhaust or lock out a different IP's bucket, including a legitimate high-volume vendor's. So "could a flood of fake calls block the vendor's real calls via rack-attack?" is generally **no**, as long as the throttle key is per-caller.

The real risk from a flood is generic worker/thread/connection exhaustion (Rule 2). The throttle helps contain that cheaply — rejection happens in Rack middleware before the Rails stack loads — but doesn't eliminate it against a large distributed flood; that's an infra-capacity question, not a rack-attack config one.

## Rule 4 — consumer jobs assume the payload will misbehave

The controller authenticates, enqueues with the raw permitted params, and returns `head :no_content`. The **job** wraps its entire body in `rescue => e; Sentry.capture_exception(e); end` rather than letting a malformed or unexpected-shape payload raise and retry-loop through Active Job's retry policy. Vendors change payload shapes with little notice; treat every field as untrusted and optional even when the docs call it required.

Supporting patterns:

- **Escalate by counting a trailing window, not a counter column.** `count = EmailEvent.where(email_address: addr).where("occurred_at > ?", 24.hours.ago).count` is self-expiring (no reset logic) and correct under concurrent deliveries, unlike an incrementing column that needs its own decay/reset. Store and query `email_hmac: EmailIdentity.hmac(addr)` instead of the address, so the event table doesn't hold a plain-text copy of what `email_addresses` encrypts. The HMAC exists even for an address with no `EmailAddress` row yet.
- **Set `self.log_arguments = false` on the consumer job.** Its argument is the vendor payload, which carries the recipient address, and Active Job logs a job's arguments at info level on enqueue and on perform. Log what the job decided, naming the recipient by HMAC, as `ApplicationMailer#recipients_for_log` does.
- **Make terminal actions idempotent.** Whatever the job's disable/lock/side-effect is, make it a no-op on a second call (`return if already_done?`). Vendors redeliver on their own retry logic, so the job runs more than once for the "same" event during normal operation, not just on failure.

## Appendix — Brevo specifics

This project sends through Brevo (CLAUDE.md § Third-Party Services), so the appendix applies as written — read it when wiring up Brevo's bounce/complaint webhook.

`POST /v3/webhooks`'s `headers` field is an **array of `{key, value}` objects**, not a flat hash:

```ruby
headers: [ { key: "X-Vendor-Webhook-Token", value: token } ]   # correct
headers: { "X-Vendor-Webhook-Token" => token }                 # wrong shape, silently ignored
```

Pick `type:` deliberately — `"transactional"` vs `"marketing"` vs `"inbound"`. Register via a rake task that hits the API directly (`rake vendor:register_webhook`) rather than Brevo's web console, so the config lives in git and is reproducible when the token or URL rotates.

The registration `events` array and the delivered payload's `event` field use **different casing**:

```ruby
# registering (POST /v3/webhooks) — camelCase
events: %w[hardBounce softBounce spam blocked invalid unsubscribed delivered]

# the event Brevo later POSTs to you — snake_case
{ "event" => "hard_bounce", ... }   # not "hardBounce"
```

They also aren't a straight case conversion: payload `invalid_email` maps to registration `invalid`. Pull the exact enum from the API reference for each side rather than transliterating. Any code matching on the incoming `event` field (an allowlist, a `case`) uses the payload casing; only the one-time registration call uses camelCase.
