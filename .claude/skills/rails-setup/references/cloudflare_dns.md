# Cloudflare DNS + SSL setup

Cloudflare sits in front of the Hetzner VM as a caching reverse proxy,
handling edge SSL and CDN. The origin (the VM) uses its own SSL cert
provisioned by kamal-proxy via Let's Encrypt.

This is the second time DNS is touched. The first time was at the
registrar pointing A records direct-to-VM so `kamal setup` could
provision the LE cert. Now DNS moves to Cloudflare.

## Adding records at the current registrar (Phase 2)

(This section is referenced from Phase 2's Hetzner step, executed
**before** the Cloudflare migration below — listed here for
proximity since both touch the same kind of records.)

As soon as the Hetzner VM IP is captured during Phase 2, add the
two A records at the user's current registrar (Squarespace,
Namecheap, Cloudflare Registrar, etc.):

| Type | Name | Content |
|------|------|---------|
| A | `@`   | `<Hetzner VM IP>` |
| A | `www` | `<Hetzner VM IP>` |

Propagation runs in parallel with the rest of Phase 2 and all of
Phase 3. By the time `kamal setup` runs in Phase 4 the records are
live, and Let's Encrypt's HTTP-01 challenge can satisfy itself.

Also add the email-domain DNS records (Brevo SPF/DKIM/DMARC, or
Resend MX/TXT/DKIM) at the registrar at the same time — they too can
propagate in parallel. They'll be duplicated at Cloudflare in step 1
below before nameserver cutover.

**Delete registrar default records first.** Most registrars
prepopulate a new domain with their own defaults that conflict with
or are dead weight against the records being added:

- **Parking-page A or CNAME records** at `@` and `www` — delete
  outright; they conflict with the records being added.
- **`_domainconnect` CNAME** — registrar-automation flag; delete.
- **`_domainkey` / `_dmarc` TXT records, MX records** — most
  registrars wire up their own integrated email service by default,
  which will conflict with Resend / Brevo's authentication records.
  Delete unless the user genuinely uses the registrar's email
  service.
- **NS records** for `@` — keep until the Phase 4 Cloudflare
  nameserver cutover.

For each non-obvious record, ask the user before deleting (the
"is it safe to delete this?" hesitation is real for first-time
operators). Brevo's required DNS records, if added at the same time
as the A records, are the **exception** — those stay.

**Apex-email caveat.** Without an MX record at `@`, inbound email to
`user@yourdomain.com` bounces with "no mail server." This is fine
for projects that don't accept email at the apex (most launch
projects), but mention it explicitly — some users assume the
sending subdomain (`mail.yourdomain.com`) also handles inbound at
the apex, which it doesn't.

Confirm propagation with `dig @1.1.1.1 yourdomain.com +short`
returning the VM IP. Don't block the user on this — they can move
on; the dig check happens any time before Phase 4 step 2.

## 1. Add the domain to Cloudflare

- Cloudflare dashboard → Add a Site → enter the domain.
- Pick the **Free** plan.
- Cloudflare scans existing DNS — review what it imports.
- Add Resend's MX/TXT/DKIM records to Cloudflare (if not already imported).
- Note the two CF nameservers (e.g. `ada.ns.cloudflare.com`,
  `bob.ns.cloudflare.com`).

## 2. Update nameservers at the registrar

- Replace the existing nameservers with the two CF nameservers.
- Wait for activation. Usually minutes, can take up to 24h. CF emails
  when active.

## 3. Recreate A records in Cloudflare DNS

| Type | Name | Content | Proxy status |
|------|------|---------|--------------|
| A | `@` | `<Hetzner VM IP>` | **DNS only** (grey cloud) initially |
| A | `www` | `<Hetzner VM IP>` | **DNS only** (grey cloud) initially |

Start with grey-cloud so traffic still flows direct-to-VM during the
transition. Confirm the site still loads over HTTPS.

## 4. Flip A records to Proxied + enable Full (strict)

- Flip both A records to **Proxied** (orange cloud).
- SSL/TLS → Overview → set encryption mode to **Full (strict)**.

**Full (strict)** = Cloudflare encrypts to origin AND validates the origin
cert. The kamal-proxy LE cert satisfies this. Do NOT use:

- "Flexible" — no origin encryption; origin sees plain HTTP. Insecure.
- Plain "Full" — encrypts but doesn't validate. Allows cert spoofing.

## Cache Rule — bypass cache when a session cookie is present

Once A records are Proxied, Cloudflare edge-caches public responses. An
authenticated user can then be served a response that was cached for an
anonymous visitor — rendered without their session (e.g. a "Log in" link
instead of their own nav). Add a Cache Rule that bypasses the edge cache
whenever the Rails session cookie is present:

- Cloudflare dashboard → **Rules → Cache Rules → Create rule**.
- **Expression**: `http.cookie contains "session_id"`
- **Then** → Cache eligibility: **Bypass cache**.

The auth scaffold (`rails-authentication` skill) sets the session via
`cookies.signed.permanent[:session_id]`, so this expression matches every
authenticated request. It also matches the mid-signup `signup_session_id`
cookie — intended, those users should hit origin too. No downside:
anonymous visitors (no cookie) still get cached responses. Create this for
every project that has any authenticated, session-rendered UI.

## 5. Tighten Hetzner firewall

Lock 80 and 443 to Cloudflare IP ranges (see `firewall.md`).

## 6. Verify

- `https://yourdomain.com/` resolves and renders.
- `dig yourdomain.com +short` returns Cloudflare IPs (104.x.x.x range),
  not the Hetzner IP.
- `request.remote_ip` in a logged request reflects the actual client IP,
  not a Cloudflare IP. Confirm by viewing a Sentry event or the
  BetterStack log line for a real request.

## Let's Encrypt renewal under Cloudflare proxy

Thruster auto-renews LE certs. The HTTP-01 challenge comes from LE
servers, hits Cloudflare's edge, and CF proxies `/.well-known/acme-challenge/*`
to origin. No action needed as long as the firewall rule allows port 80
from Cloudflare IPs.

## Alternative: Cloudflare Origin CA cert

Instead of Let's Encrypt at the origin, generate a free Origin CA cert
in CF dashboard (SSL/TLS → Origin Server → Create Certificate). Lasts
up to 15 years, trusted by Cloudflare but NOT browsers. Only works when
traffic is proxied through CF — visitors who somehow bypass CF will see
cert errors. Saves the LE renewal dance entirely. Trade-off: locks the
project to Cloudflare.
