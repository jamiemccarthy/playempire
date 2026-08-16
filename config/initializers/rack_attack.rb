# Protect your app from bad actors
# See: https://github.com/rack/rack-attack

# Throttle all requests by IP
Rack::Attack.throttle("req/ip", limit: 300, period: 5.minutes) do |req|
  req.ip unless req.path.start_with?("/assets")
end

# Throttle login attempts by IP
Rack::Attack.throttle("logins/ip", limit: 5, period: 20.seconds) do |req|
  if req.path == "/session" && req.post?
    req.ip
  end
end

# Throttle login attempts by email
Rack::Attack.throttle("logins/email", limit: 5, period: 20.seconds) do |req|
  if req.path == "/session" && req.post?
    req.params["email"].to_s.downcase.presence
  end
end

# Block suspicious requests
Rack::Attack.blocklist("block suspicious requests") do |req|
  # Block if too many requests for non-existent files
  Rack::Attack::Allow2Ban.filter(req.ip, maxretry: 5, findtime: 1.minute, bantime: 1.hour) do
    req.path.include?(".php") || req.path.include?("wp-admin")
  end
end

# Optional: Configure logging
# ActiveSupport::Notifications.subscribe("rack.attack") do |name, start, finish, request_id, payload|
#   req = payload[:request]
#   Rails.logger.warn "[Rack::Attack] #{req.ip} #{req.request_method} #{req.fullpath}"
# end
