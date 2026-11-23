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

**Count throttled requests in the `throttle.rack_attack` subscriber, not in the blocklist.** Rack::Attack checks safelists, then blocklists, then throttles, so a blocklist that asks whether the current request was throttled never sees a match and never bans anyone (rack-attack 6.8.0, checked 2026-10-20). The blocklist below only reads the ban.

```ruby
# config/initializers/rack_attack.rb
class Rack::Attack
  # Generic IP throttle (catches scanners). Skip /assets so static files aren't
  # counted, and /rate_limited, where throttled_responder sends a throttled
  # browser: throttling that page too redirects the browser to itself in a
  # loop, and every round counts toward the auto-ban.
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    next if req.path.start_with?("/assets") || req.path == "/rate_limited"

    req.ip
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

  # Auto-ban IPs that keep getting throttled; the counting is in the subscriber
  # at the bottom. Solid Cache (Postgres-backed) keeps the count and the ban
  # across app restarts.
  AUTO_BAN = { maxretry: 100, findtime: 1.day, bantime: 2.weeks }.freeze

  blocklist("auto-ban") { |req| Allow2Ban.banned?("throttled:#{req.ip}") }

  def self.count_toward_auto_ban(ip) = Allow2Ban.filter("throttled:#{ip}", AUTO_BAN) { true }

  # Block obvious malware probing. Most bots try /wp-admin and *.php within the
  # first few requests; this catches them quickly without burning generic-throttle slots.
  blocklist("scan-for-php-and-wp") do |req|
    Allow2Ban.filter("scan:#{req.ip}", maxretry: 5, findtime: 1.minute, bantime: 1.hour) do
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
  Rack::Attack.count_toward_auto_ban(req.ip)
end
```

## Cloudflare interaction (load-bearing)

`req.ip` in rack-attack ultimately reads `REMOTE_ADDR` from the Rack env. If the app is behind Cloudflare without the `CloudflareRealIp` middleware (`references/configuration.md` § Cloudflare), then **every throttle keys on Cloudflare's edge IPs**, not the user's. A single bot will exhaust the throttle for everyone.

The fix MUST be at the middleware layer (run before rack-attack), not in a Rails `before_action` (rack-attack runs first).

The chain of addresses Rails sees depends on every proxy in front of Puma (kamal-proxy, then Thruster), and no spec can see the real one. After deploying, check that the client addresses in the logs, and in rack-attack's throttle log line, are visitors' addresses, not Cloudflare ranges.

The middleware and the firewall fail in opposite directions, and every throttle here depends on both:

- **Middleware missing, firewall in place** — every throttle keys on Cloudflare's edge IPs, so one bot exhausts the limit for everybody.
- **Middleware in place, firewall open** — `CF-Connecting-IP` is attacker-controlled, so a throttle is bypassed by changing one header.

`bin/check-origin-firewall` reports on both, and neither shows up in the app's own behavior.

## Auto-ban tuning

The defaults (100 throttle hits in a day → two-week ban) are deliberately conservative. Real users almost never hit 100 throttles even when fat-fingering; sustained abuse always does. A shared address (an office, a phone carrier's NAT) is the case to watch. If you tighten this, watch the throttle log line during normal operation for a week first — false positives quickly become support tickets.

Before relying on the `req/ip` limit (300 requests in 5 minutes), count the requests an ordinary page sends by itself: polling, a lookup on every keystroke, a pane that refreshes. A fast typist on a page that fetches per keystroke can pass 300, and every throttled request after that counts toward the ban. Leave such a path out of `req/ip` (as `/assets` and `/rate_limited` are) or debounce it.

To lift a ban, from a production console:

```ruby
Rack::Attack::Allow2Ban.reset("throttled:<ip>", Rack::Attack::AUTO_BAN)
```

That deletes both the ban and the count (rack-attack 6.8.0, `Fail2Ban.reset`, checked 2026-10-29).

Two weeks is about as long as Solid Cache keeps an entry (its default `max_age`, solid_cache 1.0.10), so a longer `bantime` would be cut short without saying so, and size eviction can end a ban sooner. For a longer or reviewable ban, keep bans in an ActiveRecord model (`BlockedIp`) instead. The auto-ban and scanner ban use different discriminator prefixes (`throttled:`, `scan:`) so they don't share a count or a ban.

## Specs

See `references/specs.md` § Rate limiting. The four essential request specs:

- Hitting `POST /session` 6× from the same IP gets a 302 to `/rate_limited` on the 6th.
- Hitting `POST /signup` 4× from the same IP within an hour gets throttled.
- After `AUTO_BAN[:maxretry]` throttled requests, an ordinary request gets 403, and stops getting it once `bantime` has passed. This is the spec that fails if the auto-ban stops counting.
- A throttled address can still load `/rate_limited` any number of times without being banned. This is the spec that fails if `/rate_limited` goes back under `req/ip`, which loops a throttled browser through its own redirect until the auto-ban fires.

Rack::Attack is **on by default, in the test environment too** (the gem's default). It counts in `Rails.cache`, which is `:null_store` in test, so nothing ever counts and no spec trips a throttle by accident — and no throttle spec can pass without its own store. The helper turns rack-attack off for untagged specs and gives tagged ones a fresh memory store:

```ruby
# spec/support/rack_attack.rb
# Off for every spec not tagged :rack_attack, so whether it is on never depends on
# which spec ran first.
Rack::Attack.enabled = false

RSpec.configure do |config|
  config.include ActiveSupport::Testing::TimeHelpers, :rack_attack

  config.before(:each, :rack_attack) do
    Rack::Attack.enabled = true
    # Rails.cache is :null_store in test, which never counts anything.
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    # Rack::Attack counts in fixed clock windows (a minute, an hour, a day). Start
    # every one together, frozen, so a spec's requests can't fall either side of a
    # boundary and be counted apart.
    travel_to Time.current.utc.beginning_of_day
  end
  config.after(:each, :rack_attack) do
    travel_back
    Rack::Attack.enabled = false
    Rack::Attack.cache.store = Rails.cache
  end
end
```

`spec/rails_helper.rb` requires support files one at a time rather than globbing `spec/support/`, and `require_relative "support/rack_attack"` is among them. Without it the hook never loads, rack-attack stays at its default for every spec, and the throttle specs fail as though nothing were counted.

A throttle spec sends a burst against a fixed window: Rack::Attack keys each count on `Time.now.to_i / period` (rack-attack 6.8.0), so a burst that straddles a boundary is counted as two smaller ones and the throttle never fires. In one fork the scanner ban's five requests in a minute fell either side of a minute boundary, and CI got 200 where it expected 403. The hook pins the clock for every tagged example, so no example can forget to (the general rule is in the `rails-testing` skill, `references/rspec-patterns.md` § "Pin the clock in any spec that counts against a time window"). The specs below move time with `travel`, which works inside a pinned clock.

The auto-ban spec, tagged `:rack_attack` (the first five sign-ins in a minute pass, every one after that is throttled):

```ruby
describe "auto-ban", :rack_attack do
  it "blocks an address for AUTO_BAN[:bantime] once it has been throttled AUTO_BAN[:maxretry] times in a day" do
    limit = Rack::Attack::AUTO_BAN[:maxretry]
    (5 + limit - 1).times { post session_path, params: { email_address: "x@example.com", password: "wrong" } }
    get "/up"
    expect(response).to have_http_status(:ok)

    post session_path, params: { email_address: "x@example.com", password: "wrong" }
    get "/up"
    expect(response).to have_http_status(:forbidden)

    # In seconds: a calendar travel across a daylight-saving change would move an hour too far.
    travel (Rack::Attack::AUTO_BAN[:bantime] - 1.minute).to_i
    get "/up"
    expect(response).to have_http_status(:forbidden)

    travel 2.minutes
    get "/up"
    expect(response).to have_http_status(:ok)
  end
end
```

The `/rate_limited` spec, also tagged `:rack_attack`. `req/ip` allows 300 requests in 5 minutes, so the 301st is the first throttled one:

```ruby
describe "the rate-limited page", :rack_attack do
  it "stays reachable for a throttled address, and visiting it doesn't count toward the auto-ban" do
    301.times { get "/up" }
    expect(response).to redirect_to("/rate_limited")

    (Rack::Attack::AUTO_BAN[:maxretry] + 1).times { get "/rate_limited" }
    expect(response).to have_http_status(:too_many_requests)

    travel 6.minutes
    get "/up"
    expect(response).to have_http_status(:ok)
  end
end
```

With `/rate_limited` under `req/ip`, the second expectation gets 403: the visits to the page were throttled, counted, and banned the address (checked against rack-attack 6.8.0, 2026-11-22).

**Stubbing the controller's own `rate_limit`.** Rails 8's `rate_limit` counts in the controller's `cache_store`, which is `Rails.cache` — the same object rack-attack uses outside the helper above. A spec that stubs `cache_store.increment` to push the controller over its limit pushes every rack-attack counter over too, and rack-attack then redirects to `/rate_limited` before the controller runs. Stub only the controller's key, which Rails builds as `rate-limit:<controller path>:<by>` (with the `name:` option, if given, before `<by>`):

```ruby
store = SessionsController.cache_store
allow(store).to receive(:increment).and_call_original
allow(store).to receive(:increment).with(/\Arate-limit:sessions:/, any_args).and_return(11)
```

(`rate-limit:` key format checked in actionpack 8.1.3, `ActionController::RateLimiting#rate_limiting`, 2026-10-27.)
