class Rack::Attack
  # The gateway posts once per Empire command plus once per asynchronous
  # message, all from one address, which would exhaust the generic throttle
  # below during ordinary play. Exempt it — but only when it presents the
  # shared secret, so an unauthenticated flood at /internal/ is still counted
  # and still gets a 401.
  safelist("gateway output") do |req|
    next false unless req.path.start_with?("/internal/")

    expected = ENV["EMPIRE_GATEWAY_SECRET"].to_s
    provided = req.get_header("HTTP_AUTHORIZATION").to_s.delete_prefix("Bearer ")
    expected.present? && ActiveSupport::SecurityUtils.secure_compare(provided, expected)
  end

  # The play page looks up command help on each keystroke. The lookup never
  # reaches Empire, and a fast typist sends hundreds in a few minutes, which
  # the generic throttle would take for a scan.
  TYPING_LOOKUP = %r{\A/games/[^/]+/command_help\z}

  # Generic IP throttle (catches scanners). Not counted: static files, typing
  # lookups, and the /rate_limited page a throttled request is sent to, which
  # would otherwise be throttled in turn and redirect to itself, each
  # redirect counting toward the auto-ban below.
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    next if req.path.start_with?("/assets") || req.path == "/rate_limited" || TYPING_LOOKUP.match?(req.path)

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

  # Forum writes: per address, across accounts. Forum::ThreadsController and
  # Forum::PostsController also limit each player (D-54).
  throttle("forum/ip", limit: 30, period: 10.minutes) { |r| r.ip if forum_write?(r) }

  # Auto-ban IPs that keep getting throttled. Blocklists run before throttles,
  # so the throttled requests are counted in the throttle.rack_attack
  # subscriber at the bottom and this only reads the ban. Solid Cache
  # (Postgres-backed) keeps the count and the ban across app restarts, but
  # drops entries after about two weeks (its default max_age), so a longer ban
  # would be cut short; size eviction can end one sooner.
  AUTO_BAN = { maxretry: 100, findtime: 1.day, bantime: 2.weeks }.freeze

  blocklist("auto-ban") { |req| Allow2Ban.banned?("throttled:#{req.ip}") }

  def self.count_toward_auto_ban(ip) = Allow2Ban.filter("throttled:#{ip}", AUTO_BAN) { true }

  # Block obvious malware probing. Most bots try /wp-admin and *.php within the
  # first few requests; this catches them quickly without burning generic-throttle slots.
  # The "scan:" prefix keeps its count and ban apart from the auto-ban's.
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
  def self.forum_write?(r)         = r.post? && r.path.start_with?("/forum/")
  def self.email_param(r)          = r.params["email_address"].to_s.downcase.presence
end

ActiveSupport::Notifications.subscribe("throttle.rack_attack") do |_n, _s, _f, _id, payload|
  req = payload[:request]
  # The path only: the query string can hold a live secret_token, and
  # filter_parameters doesn't apply here.
  Rails.logger.warn("[rack-attack] throttled #{req.ip} #{req.request_method} #{req.path}")
  Rack::Attack.count_toward_auto_ban(req.ip)
end
