# Hetzner Cloud Firewall

Configured manually in the Hetzner dashboard — no automation. The
firewall has two states across the lifetime of a new project: an
**initial** state that lets `kamal setup` succeed with DNS pointing
directly at the VM, and a **final** state that locks ports 80/443 to
Cloudflare's IP ranges once DNS is moved to Cloudflare.

## Initial state (during `kamal setup`, DNS pointing direct-to-VM)

| Direction | Protocol | Port | Source | Why |
|-----------|----------|------|--------|-----|
| Inbound | TCP | 22 | Any | GHA deploys via SSH key-auth (runner IPs change daily, can't allowlist) |
| Inbound | TCP | 80 | Any | Let's Encrypt HTTP-01 challenge during `kamal setup` |
| Inbound | TCP | 443 | Any | First HTTPS hit after cert provisions |

## Final state (after DNS is on Cloudflare and proxied)

| Direction | Protocol | Port | Source | Why |
|-----------|----------|------|--------|-----|
| Inbound | TCP | 22 | Any | Same as above |
| Inbound | TCP | 80 | Cloudflare IP ranges | LE renewal traverses CF proxy |
| Inbound | TCP | 443 | Cloudflare IP ranges | **LOAD-BEARING** — see below |

The 443 → CF restriction is **not optional**. The
`CloudflareRealIp` middleware (see `cloudflare_real_ip.rb`) trusts
`CF-Connecting-IP` unconditionally to compute `request.remote_ip`. If
443 is open to the world, an attacker can spoof that header by hitting
the origin directly, and rate limiting / IP banning collapse. The
firewall is what makes the trust safe.

## Cloudflare IP ranges

Get the current list from https://www.cloudflare.com/ips/ — refresh the
firewall rule periodically (no automation). The list rotates slowly;
once or twice a year is enough.

## Caveat — DNS-only ("grey cloud") records break LE renewal

If a DNS record is flipped to "DNS only" (grey cloud), traffic bypasses
Cloudflare and hits the VM directly. With 80/443 locked to CF IPs,
Let's Encrypt's HTTP-01 challenge — which comes from random LE IPs, not
CF — will fail. There's no stable LE IP allowlist published. To
temporarily switch a record to grey-cloud, loosen the firewall first.
