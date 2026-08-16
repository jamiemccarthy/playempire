#
# Replace the stock rack-attack initializer that ships with the gem (which
# references endpoints that don't exist yet) with this. Adds login/signup
# throttles later via the rails-authentication skill.
#
class Rack::Attack
  # Generic IP throttle (catches scanners). Skip /assets so static asset
  # loading doesn't burn through the budget.
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    req.ip unless req.path.start_with?("/assets")
  end

  # Auto-ban IPs that rack up 429s. Once an IP exceeds the threshold, ban
  # for ~forever. Allow2Ban makes the ban sticky in Rails.cache.
  blocklist("auto-ban") do |req|
    Allow2Ban.filter(req.ip, maxretry: 100, findtime: 1.day, bantime: 100.years) do
      req.env["rack.attack.matched"].present? &&
        req.env["rack.attack.match_type"] == :throttle
    end
  end

  # Block obvious malware probing. Five hits on PHP / wp-admin paths in a
  # minute → one-hour ban. Tune as new patterns emerge.
  blocklist("scan-for-php-and-wp") do |req|
    Allow2Ban.filter(req.ip, maxretry: 5, findtime: 1.minute, bantime: 1.hour) do
      req.path.include?(".php") || req.path.include?("wp-admin")
    end
  end

  # Friendly 429 page. Create a static "rate_limited" route + view, or
  # change this responder to render JSON, etc.
  self.throttled_responder = ->(_req) {
    [ 302, { "Location" => "/rate_limited", "Content-Type" => "text/html" }, [] ]
  }
end

ActiveSupport::Notifications.subscribe("throttle.rack_attack") do |_n, _s, _f, _id, payload|
  req = payload[:request]
  Rails.logger.warn("[rack-attack] throttled #{req.ip} #{req.request_method} #{req.fullpath}")
end
