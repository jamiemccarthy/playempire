require "ipaddr"

# Rewrites the client IP from Cloudflare's CF-Connecting-IP header, but only
# for connections that actually arrived through Cloudflare.
#
# rack-attack throttles on the client IP. Without this middleware every request
# carries a Cloudflare edge address, so one visitor's burst throttles, and can
# get banned, everyone who shares that edge. Trusting the header from anywhere
# has the opposite problem: anyone who reaches the origin directly could set it
# to whatever they liked, evading throttles and poisoning logs and Sentry. So
# the header is honored only when the connection's peer is a Cloudflare address.
#
# Install: copy to app/middleware/cloudflare_real_ip.rb, then in
# config/application.rb:
#
#   require_relative "../app/middleware/cloudflare_real_ip"
#   config.middleware.insert_before ActionDispatch::RemoteIp, CloudflareRealIp
class CloudflareRealIp
  HEADER = "HTTP_CF_CONNECTING_IP".freeze
  FORWARDED_FOR = "HTTP_X_FORWARDED_FOR".freeze

  # Headers a client can send that ActionDispatch::RemoteIp also reads. Nothing
  # in our own proxy chain sets them. Left in place, a value that disagrees with
  # X-Forwarded-For makes Rails raise IpSpoofAttackError (a 500 for that
  # visitor) on 8.1.4.1, and on 8.1.0–8.1.4 let the visitor choose their own
  # request.remote_ip.
  CLIENT_SUPPLIED_IP_HEADERS = %w[HTTP_FORWARDED HTTP_CLIENT_IP].freeze

  # https://www.cloudflare.com/ips-v4/ and /ips-v6/ — unchanged between
  # 2026-08-17 and 2026-11-22. Cloudflare changes these rarely; re-check if
  # logged client addresses start showing Cloudflare ranges.
  CLOUDFLARE_RANGES = %w[
    173.245.48.0/20
    103.21.244.0/22
    103.22.200.0/22
    103.31.4.0/22
    141.101.64.0/18
    108.162.192.0/18
    190.93.240.0/20
    188.114.96.0/20
    197.234.240.0/22
    198.41.128.0/17
    162.158.0.0/15
    104.16.0.0/13
    104.24.0.0/14
    172.64.0.0/13
    131.0.72.0/22
    2400:cb00::/32
    2606:4700::/32
    2803:f800::/32
    2405:b500::/32
    2405:8100::/32
    2a06:98c0::/29
    2c0f:f248::/32
  ].map { |range| IPAddr.new(range) }.freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    CLIENT_SUPPLIED_IP_HEADERS.each { |name| env.delete(name) }

    if (real_ip = trusted_client_ip(env))
      env["REMOTE_ADDR"] = real_ip
      # Rewrite X-Forwarded-For too. ActionDispatch::RemoteIp walks the
      # forwarded chain before it looks at REMOTE_ADDR, and that chain ends in
      # the Cloudflare edge address.
      env[FORWARDED_FOR] = real_ip
    end

    @app.call(env)
  end

  private

  def trusted_client_ip(env)
    claimed = env[HEADER].to_s.strip
    return nil if claimed.empty?
    return nil unless parse(claimed)          # ignore anything not an IP
    return nil unless from_cloudflare?(env)

    claimed
  end

  # The request reaches Puma through: browser → Cloudflare edge → kamal-proxy →
  # Thruster (in the container) → Puma. kamal-proxy appends the address it
  # accepted the connection from, and Thruster then appends kamal-proxy's own
  # private address. So one private or loopback entry at the end is our own hop
  # and is skipped. Only one, so nothing else on a private network can add an
  # entry of its own and pass. Earlier entries are client-supplied and prove
  # nothing. REMOTE_ADDR is no use here: behind the proxies it is a container
  # address, never a Cloudflare one. Without Thruster there is no private entry
  # and nothing is skipped.
  def from_cloudflare?(env)
    addresses = env[FORWARDED_FOR].to_s.split(",").map { |entry| parse(entry.strip) }
    addresses.pop if addresses.last && own_hop?(addresses.last)
    address = addresses.last
    return false unless address

    CLOUDFLARE_RANGES.any? { |range| range.family == address.family && range.include?(address) }
  end

  def own_hop?(address)
    ActionDispatch::RemoteIp::TRUSTED_PROXIES.any? { |range| range.family == address.family && range.include?(address) }
  end

  def parse(string)
    IPAddr.new(string)
  rescue IPAddr::Error, ArgumentError
    nil
  end
end
