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

## 2. Confirm the records in Cloudflare — before the cutover

**Cloudflare's assigned nameservers answer for the zone as soon as it is
created**, long before the registrar points at them. Querying them
directly reads exactly what Cloudflare will serve after the cutover,
while the rest of the world still gets the registrar's answers. That
turns "did the import work?" from a dashboard eyeball into a mechanical
check — which matters, because the import scrapes the old registrar's
zone and silently drops records it cannot parse.

Take the two assigned nameservers from the zone's Overview page and
query each record you expect:

```bash
NS=<something>.ns.cloudflare.com

dig @$NS yourdomain.com A +short
dig @$NS www.yourdomain.com A +short
dig @$NS yourdomain.com TXT +short
dig @$NS mail.yourdomain.com TXT +short
dig @$NS _dmarc.mail.yourdomain.com TXT +short
dig @$NS <selector1>._domainkey.mail.yourdomain.com CNAME +short
dig @$NS <selector2>._domainkey.mail.yourdomain.com CNAME +short
```

An empty answer means the record did not import. Add it by hand now,
before cutting over.

**This also reads the proxy state of each record**, which is otherwise a
dashboard-only detail:

- A grey-cloud (DNS-only) record answers with the real value — the VM's
  IP, or the hostname a CNAME points at.
- An orange-cloud (Proxied) record answers with Cloudflare edge
  addresses (`104.x` / `172.6x`) instead.

Before `kamal setup`, both A records must be grey. The email
authentication records must be grey **permanently**: proxying a DKIM
CNAME makes Cloudflare answer with its own address instead of the
provider's signing host, and signatures stop validating.

Query a specific record type, never `ANY`. Cloudflare declines ANY
queries by design and answers `HINFO "RFC8482"`, which reads like an
empty zone.

### DKIM selector names hang off the sending subdomain

Provider dashboards show the DKIM selectors relative to the sending
domain, because the dashboard is already scoped to it — Brevo displays
`brevo1._domainkey` and `brevo2._domainkey`, and Resend has its own
selector name. With this skill's isolated `mail.<domain>` sending
subdomain, **the name to query is the full one**:
`brevo1._domainkey.mail.<domain>`, not `brevo1._domainkey.<domain>`.

Querying the apex form returns nothing and reads as a missing record,
which sends the operator back to the provider to re-add records that
were already correct.

## 3. Check for DNSSEC before touching nameservers

**Do this before the cutover, not after.** If the domain is signed and
the nameservers move without the parent's DS record being removed first,
the domain stops resolving for most of the internet.

```bash
dig DS yourdomain.com +short
```

A non-empty answer means DNSSEC is on. Then:

1. **Disable DNSSEC at the registrar** and wait for the DS record to
   disappear from the parent zone — `dig DS yourdomain.com +short`
   returns empty. DS TTL is typically 3600, so this is about an hour.
2. **Only then change nameservers** (§ 4).
3. **Re-enable DNSSEC from Cloudflare afterwards** (§ 9), which is
   optional and depends on registrar support.

### Why the order matters

Registrars disable zone signing as part of a nameserver change —
Squarespace warns about it explicitly and makes you accept it. But the
**DS record stays published in the parent zone** (the `.org` registry,
say) until it is separately removed. That leaves a contradiction the DNS
system is designed to treat as an attack: the registry says *this zone is
signed with key N*, and the delegated nameservers return unsigned answers
with no DNSKEY and no RRSIG.

Every validating resolver returns **SERVFAIL**. Not NXDOMAIN, not a stale
answer — the domain stops existing for most of the internet, 1.1.1.1 and
8.8.8.8 included. The delegation does not even need to have propagated
for this to bite; signing stopping is enough while the stale DS stands.

See § Troubleshooting for the two commands that identify it, and for
recovery if someone is already mid-cutover.

## 4. Update nameservers at the registrar

- Replace the existing nameservers with the two CF nameservers.
- Wait for activation. Usually minutes, can take up to 24h. CF emails
  when active.

## 5. Wait for the zone to report Active

**Check the Cloudflare Overview page and wait for the zone to say
Active before flipping anything to Proxied.** Cloudflare will not serve
proxied records until it has verified the delegation itself, and that
check runs on its own schedule — the dashboard says "typically 1-2 hours
but may take up to 24 hours," and a manual "Check nameservers now"
answers "please wait a few hours."

While the zone is **Pending**, the orange-cloud toggle appears set in the
records list and does nothing. It is inert, not broken. Every symptom
points at the toggle instead of the zone: `dig` against Cloudflare's own
nameservers returns the origin IP, responses carry no `cf-ray` and no
`server: cloudflare`, the origin certificate is served instead of
Cloudflare's, and the origin stays directly reachable. The banner
explaining this is on the **Overview** page, not the DNS page where the
work is happening.

**Then wait for the edge certificate.** On a newly Active zone, Universal
SSL takes a few minutes to issue. Records proxied before it is ready
serve certificate warnings to visitors — alarming, and self-resolving.
Confirm under **SSL/TLS → Edge Certificates** first.

## 6. Confirm A records in Cloudflare DNS

| Type | Name | Content | Proxy status |
|------|------|---------|--------------|
| A | `@` | `<Hetzner VM IP>` | **DNS only** (grey cloud) initially |
| A | `www` | `<Hetzner VM IP>` | **DNS only** (grey cloud) initially |

Grey-cloud first so traffic still flows direct-to-VM during the
transition. Confirm the site still loads over HTTPS.

## 7. Flip A records to Proxied + enable Full (strict)

- Flip both A records to **Proxied** (orange cloud).
- SSL/TLS → Overview → set encryption mode to **Full (strict)**.

Confirm the flip actually took by querying Cloudflare's own
nameservers, which reflects proxy state instantly with no resolver
cache in the path:

```bash
dig @<one-of-your-cf-nameservers> yourdomain.com A +short
```

A proxied record returns **two IPv4 addresses and an AAAA**, in
Cloudflare's ranges. A grey-cloud record returns the single origin A
record and no AAAA — a missing AAAA is the fastest "not proxied yet"
signal.

**Full (strict)** = Cloudflare encrypts to origin AND validates the origin
cert. The kamal-proxy LE cert satisfies this. Do NOT use:

- "Flexible" — no origin encryption; origin sees plain HTTP. Insecure.
- Plain "Full" — encrypts but doesn't validate. Allows cert spoofing.

Failure signatures for a wrong choice: **Full (strict) against an origin
cert Cloudflare cannot validate returns 526**. **Flexible against an
origin that already redirects HTTP→HTTPS produces an infinite redirect
loop.** A 200 through the edge is positive confirmation that strict
validation succeeded.

## 8. Redirect `www` to the apex

`config/deploy.yml` sets a single `proxy.host`, so kamal-proxy has no
route for `www.<domain>` and no certificate covering it. Without this
step, anyone who types `www` gets a Cloudflare error page — 404 over
HTTP (no matching service at kamal-proxy) and 525 over HTTPS
(Cloudflare cannot complete the origin TLS handshake for that hostname).

`config/environments/production.rb` lists `/.*\.<domain>/` in
`config.hosts`, which makes this look configured. Rails never sees the
request.

- Cloudflare dashboard → **Rules → Redirect Rules → Create rule**.
- **If**: `http.host eq "www.<domain>"`
- **Then**: static redirect to
  `concat("https://<domain>", http.request.uri.path)`, status **301**,
  preserve query string.

The origin then never sees the hostname, needs no second certificate,
and the redirect resolves at the edge instead of crossing to the VM.

Adding `www` to `proxy.host` in `config/deploy.yml` also works, but it
is worse: kamal-proxy fetches a second certificate, both hostnames then
serve identical content, and a canonical redirect has to be written in
Rails anyway.

## Cache Rule — bypass cache when a session cookie is present

**This is a guard for later, not an active fix.** Cloudflare does not
cache HTML by default; a freshly proxied zone returns
`cf-cache-status: DYNAMIC` for HTML. The rule matters the moment someone
adds a "Cache Everything" rule — which is exactly when nobody remembers
to add it. Create it now; don't think of it as plugging a live hole.

What it prevents: **a cached HTML page carries one visitor's CSRF token**,
and serving it to another produces `InvalidAuthenticityToken` on their
first form submission. (The nav rendering for the wrong user is the
visible symptom; the token is the reproducible failure.)

- Cloudflare dashboard → **Rules → Cache Rules → Create rule**.
- **Expression**:

  ```
  (http.cookie contains "session_id" or http.cookie contains "_<app>_session")
  and not starts_with(http.request.uri.path, "/assets/")
  ```

- **Then** → Cache eligibility: **Bypass cache**.

Substitute the project's snake_case name for `<app>`.

Both halves of the expression are load-bearing:

- **Two cookie names, because Rails' own session cookie is
  `_<app>_session`** and `session_id` is not a substring of it. The
  `session_id` name is what the `rails-authentication` skill sets via
  `cookies.signed.permanent[:session_id]`; a project that has not run
  that skill yet — which is every project at this point in `rails-setup`
  — would match nothing. The expression also catches the mid-signup
  `signup_session_id` cookie, which is intended.
- **The `/assets/` exclusion, because Rails sets the session cookie with
  `path=/`**, so it accompanies every request including static assets.
  Without the exclusion the rule turns an edge-cached stylesheet
  (`cache-control: public, max-age=31556952`) into an origin fetch for
  every visitor holding a session cookie — and **Rails sets a session
  cookie on anonymous first visits**, because the CSRF token lives in the
  session. So the rule reads as "bypass for logged-in users" but would
  behave as "bypass for all returning visitors, including their CSS and
  JS." Asset filenames are digest-stamped, so their content cannot differ
  between users and caching them regardless of session is always safe.

Assets served from the R2 custom domain are unaffected either way: the
session cookie has no `Domain` attribute, so it is host-only and is never
sent to the assets subdomain.

## 9. Tighten Hetzner firewall

Lock 80 and 443 to Cloudflare IP ranges (see `firewall.md`).

## 10. Verify

- `https://yourdomain.com/` resolves and renders.
- `dig yourdomain.com +short` returns Cloudflare IPs (104.x.x.x range),
  not the Hetzner IP.
- `www.yourdomain.com` redirects to the apex over **both** HTTP and
  HTTPS:

  ```bash
  curl -sS -o /dev/null -w "%{http_code}\n" http://www.yourdomain.com/
  curl -sS -o /dev/null -w "%{http_code}\n" https://www.yourdomain.com/
  ```

  Both should be 301. A 404 means the redirect rule is missing and
  kamal-proxy has no route; a 525 means the same, over HTTPS, with
  Cloudflare unable to complete the origin handshake for that hostname.
- `request.remote_ip` in a logged request reflects the actual client IP,
  not a Cloudflare IP. Confirm by viewing a Sentry event or the
  BetterStack log line for a real request.

## 11. Re-enable DNSSEC from Cloudflare (optional)

Worth doing if the registrar supports it, but present it as optional —
a half-finished attempt looks alarming and is not.

Cloudflare's DNSSEC control is at
`/<account-id>/<domain>/dns/settings`, **not** on the DNS records page.
Clicking Enable signs the zone immediately and gives you a DS record —
key tag, algorithm, digest type, digest — to publish at the registrar.

**The DS record is a registration-level setting, not a DNS record.** The
natural place to look is the registrar's DNS records editor, and it is
never there: the DS lives in the parent zone and the registrar publishes
it on the registrant's behalf. Squarespace's DNS editor
(`/domains/managed/<domain>/dns/dns-settings`) has no such field by
design; its DNSSEC page is separate, at
`/domains/managed/<domain>/dns/dnssec`, documented under "Adding
third-party DNSSEC protection". Other registrars vary, and some have
nowhere to put it at all.

If your registrar has nowhere to put it, stop there. **A signed zone
with no DS at the parent is treated as unsigned, which is harmless.**
The dangerous combination is the reverse — a DS with no signing — which
is what takes the domain offline. Leaving Cloudflare's signing enabled
costs nothing and means you are one paste from finished if registrar
support appears later.

Confirming it worked, since "nothing broke" is not proof that DNSSEC is
on:

```bash
dig @1.1.1.1 yourdomain.com A +dnssec | grep '^;; flags:'   # want 'ad'
dig @1.1.1.1 dnssec-failed.org A | grep 'status:'           # want SERVFAIL
```

The `ad` (authenticated data) flag means the resolver cryptographically
validated the answer. The second query is the control: it confirms the
resolver actually validates, so an `ad` flag from the first means
something. Also check the DS key tag at the registry now matches
Cloudflare's key rather than the old provider's.

**How much this is worth, so you can judge whether to chase it.**
Without DNSSEC, an attacker who forges a DNS answer still cannot present
a valid certificate for the domain, and `force_ssl`'s HSTS header
(`max-age=63072000; includeSubDomains`) closes the plain-HTTP downgrade
path for any browser that has visited once. DNSSEC here is defense in
depth, not a hole in the default stack.

## Troubleshooting

**SERVFAIL from public resolvers right after a nameserver change.** Test
whether it is DNSSEC:

```bash
dig @1.1.1.1 yourdomain.com A | grep status:   # SERVFAIL
dig +cd @1.1.1.1 yourdomain.com A +short       # resolves fine
```

`+cd` (checking disabled) succeeding while the normal query SERVFAILs is
the signature of a DNSSEC failure, and is the fastest way to tell "DNS is
broken" from "DNSSEC is broken." Everything else looks healthy while this
is happening: the origin serves fine under
`curl --resolve yourdomain.com:443:<VM IP>`, and both the old and new
nameservers hold correct data.

Recovery, mid-cutover: either remove the DS record at the registrar
(correct; about an hour for the registry to update), or re-enable signing
at the old DNS host so the zone matches the DS again (faster, but has to
be undone before the cutover can proceed). For a pre-launch site with no
traffic, removing the DS and waiting is fine.

**Proxied records still returning the origin IP.** The zone is probably
still Pending — see § 5. Confirm with
`dig @<cf-ns> yourdomain.com A +short`: a proxied record returns two
IPv4 addresses and an AAAA.

**526 through the edge.** Full (strict) with an origin certificate
Cloudflare cannot validate. **Infinite redirect loop.** Flexible against
an origin that already redirects HTTP→HTTPS. Both are § 7.

**525 on `www` only.** The `www` redirect rule is missing — § 8.

**DKIM signatures failing.** Either the record is orange-clouded (§ 2)
or it was queried at the apex rather than under the sending subdomain
(§ 2, DKIM selector names).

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
