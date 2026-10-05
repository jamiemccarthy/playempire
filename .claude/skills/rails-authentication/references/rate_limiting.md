# Rate limiting (rack-attack)

Replace `config/initializers/rack_attack.rb` wholesale with the file below. Adjust thresholds to taste, but don't drop the auto-ban list — bot operators retry forever, and a one-shot 429 just slows them down.

## Pre-flight: Solid Cache must be the rack-attack store

Bans are stored in `Rails.cache`. If `Rails.cache` is `:memory_store`, bans evaporate on restart. The skill assumes Solid Cache (Postgres-backed) is wired up.

Two specific gotchas worth verifying before this phase:

1. **`solid_queue.connects_to` and `solid_cache.connects_to`** (for single-DB setups where queue/cache share the primary DB) MUST live in `config/application.rb`, NOT in `config/environments/production.rb`. The gem default loads after environment config and silently re-overrides. Symptoms when wrong: jobs/cache target a missing DB, mailers fail silently in production.
2. **Solid Queue must run in production**. With Puma, set `SOLID_QUEUE_IN_PUMA=true` in `config/deploy.yml` `env.clear`. `config/puma.rb` gates `plugin :solid_queue` on this var. Without it, no workers run, jobs queue silently, and verification / reset emails never send.

If you're unsure either is right, run:

```sh
bundle exec kamal console
> Rails.cache.class            # should be SolidCache::Store
> SolidQueue::Process.count    # should be > 0 in production
```

Use the `console` alias, not a bare `kamal app exec`. The alias passes
`--reuse`, which runs inside the container already serving traffic; the
`app exec` branches that start a *new* container first run `docker login` on
the production host, leaving that registry token in `/root/.docker/config.json`
until someone removes it.

## The full file

```ruby
# config/initializers/rack_attack.rb
class Rack::Attack
  # Generic IP throttle (catches scanners) — skip /assets so static files aren't counted
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    req.ip unless req.path.start_with?("/assets")
  end

  # Sign-in: 5/min and 20/hour, by IP and by email.
  # Two axes because either alone is gameable: rotating IPs against one email,
  # or one IP guessing many emails.
  throttle("signin/ip/min",     limit: 5,  period: 1.minute) { |r| r.ip if signin_post?(r) }
  throttle("signin/ip/hour",    limit: 20, period: 1.hour)   { |r| r.ip if signin_post?(r) }
  throttle("signin/email/min",  limit: 5,  period: 1.minute) { |r| email_param(r) if signin_post?(r) }
  throttle("signin/email/hour", limit: 20, period: 1.hour)   { |r| email_param(r) if signin_post?(r) }

  # Signup email send: 3/hour and 12/day per IP and per email.
  # Tighter than signin because each successful signup costs us an outbound email.
  throttle("signup/ip/hour",    limit: 3,  period: 1.hour) { |r| r.ip if signup_post?(r) }
  throttle("signup/ip/day",     limit: 12, period: 1.day)  { |r| r.ip if signup_post?(r) }
  throttle("signup/email/hour", limit: 3,  period: 1.hour) { |r| email_param(r) if signup_post?(r) }
  throttle("signup/email/day",  limit: 12, period: 1.day)  { |r| email_param(r) if signup_post?(r) }

  # Forgot password: per-IP only — per-email 3-day cooldown is enforced in the
  # controller, which is what protects against rotating-IP email-bombing of a
  # single user.
  throttle("password_reset/ip/hour", limit: 10, period: 1.hour) { |r| r.ip if password_reset_post?(r) }

  # Auto-ban IPs that rack up 429s. Once an IP exceeds the threshold, ban for
  # ~forever. Solid Cache (Postgres-backed) persists this across app restarts.
  blocklist("auto-ban") do |req|
    Allow2Ban.filter(req.ip, maxretry: 100, findtime: 1.day, bantime: 100.years) do
      req.env["rack.attack.matched"].present? &&
        req.env["rack.attack.match_type"] == :throttle
    end
  end

  # Block obvious malware probing. Most bots try /wp-admin and *.php within the
  # first few requests; this catches them quickly without burning generic-throttle slots.
  blocklist("scan-for-php-and-wp") do |req|
    Allow2Ban.filter(req.ip, maxretry: 5, findtime: 1.minute, bantime: 1.hour) do
      req.path.include?(".php") || req.path.include?("wp-admin")
    end
  end

  # Friendly 429 page — redirect rather than 429 inline so the user sees a
  # styled page that matches the rest of the app.
  self.throttled_responder = ->(_req) {
    [ 302, { "Location" => "/rate_limited", "Content-Type" => "text/html" }, [] ]
  }

  def self.signin_post?(r)         = r.path == "/session" && r.post?
  def self.signup_post?(r)         = r.path == "/signup"  && r.post?
  def self.password_reset_post?(r) = r.path == "/password_reset" && r.post?
  def self.email_param(r)          = r.params["email_address"].to_s.downcase.presence
end

ActiveSupport::Notifications.subscribe("throttle.rack_attack") do |_n, _s, _f, _id, payload|
  req = payload[:request]
  Rails.logger.warn("[rack-attack] throttled #{req.ip} #{req.request_method} #{req.fullpath}")
end
```

## Cloudflare interaction (load-bearing)

`req.ip` in rack-attack ultimately reads `REMOTE_ADDR` from the Rack env. If the app is behind Cloudflare without the `CloudflareRealIp` middleware (`references/configuration.md` § Cloudflare), then **every throttle keys on Cloudflare's edge IPs**, not the user's. A single bot will exhaust the throttle for everyone.

The fix MUST be at the middleware layer (run before rack-attack), not in a Rails `before_action` (rack-attack runs first). Verify by sending a request with `CF-Connecting-IP: 203.0.113.42` and confirming `request.remote_ip` reflects it.

The middleware and the firewall fail in opposite directions, and every throttle here depends on both:

- **Middleware missing, firewall in place** — every throttle keys on Cloudflare's edge IPs, so one bot exhausts the limit for everybody.
- **Middleware in place, firewall open** — `CF-Connecting-IP` is attacker-controlled, so a throttle is bypassed by changing one header.

`bin/check-origin-firewall` reports on both, and neither shows up in the app's own behavior.

## Auto-ban tuning

The defaults (100 throttle hits in a day → 100-year ban) are deliberately conservative. Real users almost never hit 100 throttles even when fat-fingering; sustained abuse always does. If you tighten this, watch the throttle log line during normal operation for a week first — false positives quickly become support tickets.

The `100.years` ban is a stand-in for "permanent." When admin tooling exists (out of scope for this skill), promote the auto-ban list to a `BlockedIp` ActiveRecord model so a human can review and unban. Until then, an IP gets a fresh ban any time it slips back into the cache, and the cache key TTL keeps the data manageable.

## Specs

See `references/specs.md` § Rate limiting. The two essential request specs:

- Hitting `POST /session` 6× from the same IP gets a 302 to `/rate_limited` on the 6th.
- Hitting `POST /signup` 4× from the same IP within an hour gets throttled.

For tests to work, you'll need to enable rack-attack in test mode (`Rack::Attack.enabled = true`) inside the spec, and clear `Rack::Attack.cache.store` between tests. The grafted helper:

```ruby
# spec/support/rack_attack.rb
RSpec.configure do |config|
  config.before(:each, :rack_attack) do
    Rack::Attack.enabled = true
    Rack::Attack.cache.store.clear
  end
  config.after(:each, :rack_attack) do
    Rack::Attack.enabled = false
  end
end
```

Tag relevant specs with `:rack_attack` to opt in. Leave it disabled by default so unrelated tests don't have to think about throttles.
