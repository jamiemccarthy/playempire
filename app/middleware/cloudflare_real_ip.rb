require "ipaddr"

# Rewrites the client IP from Cloudflare's CF-Connecting-IP header, but only
# for connections that actually arrived through Cloudflare.
#
# rack-attack throttles on request.remote_ip. Without this middleware every
# request carries a Cloudflare edge address, so one visitor's burst would
# throttle everyone. Trusting the header unconditionally has the mirror-image
# problem: anyone who reaches the origin directly could set it to whatever
# they liked and both evade throttling and poison logs and Sentry. So the
# header is honored only when the connection's peer is a Cloudflare address.
class CloudflareRealIp
  HEADER = "HTTP_CF_CONNECTING_IP".freeze
  FORWARDED_FOR = "HTTP_X_FORWARDED_FOR".freeze

  # Headers a client can send that ActionDispatch::RemoteIp also reads. Nothing
  # in our own proxy chain sets them. Left in place, a value that disagrees with
  # X-Forwarded-For makes Rails raise IpSpoofAttackError (a 500 for that
  # visitor) on 8.1.4.1, and on 8.1.0–8.1.4 let the visitor choose their own
  # request.remote_ip.
  CLIENT_SUPPLIED_IP_HEADERS = %w[HTTP_FORWARDED HTTP_CLIENT_IP].freeze

  # https://www.cloudflare.com/ips-v4/ and /ips-v6/ — fetched 2026-08-17.
  # Cloudflare changes these rarely; re-check if origin traffic starts
  # showing edge addresses as the client IP.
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
      # forwarded chain rather than reading REMOTE_ADDR, and kamal-proxy has
      # appended the Cloudflare edge address to it.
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

  # The peer is the last public entry in the incoming X-Forwarded-For chain:
  # whatever a client sends arrives first, kamal-proxy appends the address it
  # accepted the connection from, and Thruster (in front of Puma in the
  # container) appends kamal-proxy's own private address after that. So one
  # private or loopback entry at the end is our own hop and is skipped — only
  # one, so nothing else on a private network can add an entry of its own and
  # pass; earlier entries are client-supplied and prove nothing. REMOTE_ADDR is no
  # use here — behind the proxies it is a container address, never a
  # Cloudflare one.
  def from_cloudflare?(env)
    addresses = env[FORWARDED_FOR].to_s.split(",").map { |entry| parse(entry.strip) }
    addresses.pop if addresses.last && own_hop?(addresses.last)
    address = addresses.last
    return false unless address

    CLOUDFLARE_RANGES.any? do |range|
      range.family == address.family && range.include?(address)
    end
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
