# Moving a deployed app to a new domain

For an app already running on the default stack — Cloudflare in front, Kamal
on a Hetzner VM whose firewall admits only Cloudflare, Brevo for
mail, R2 for files, reCAPTCHA on signup — moving it from `old.tld` to
`new.tld`. The old domain stays registered and becomes a redirect.

Everything below was carried out on one project between 2026-09-28 and
2026-10-03, except the last section (§ 12), which waits until the new name
has run for a while. Dashboard paths and timings are as of then.

That project is this one: `playempire.org` moved to `playempire.net`, cutting
over on 2026-10-03. As of 2026-10-04, step 12's cleanup had not been done, and
CLAUDE.md § Third-Party Services says to keep the `.org` zone.

## What has to change

Start with `git grep -n 'old\.tld'`. In a stock forty-dollar-rails app, the repo side
is:

| File | What |
|---|---|
| `config/deploy.yml` | `proxy.host`, and any accessory env var holding an address at the domain |
| `config/environments/production.rb` | `active_storage.asset_host`, `action_mailer.default_url_options`, the `config.hosts` entries, comments |
| `app/mailers/application_mailer.rb` | `default from:` |
| specs | expected From addresses and URLs |
| `CLAUDE.md`, README, docs, project skills | prose and examples |

Then look for anything that names the domain without the literal string: a
CSP host list, a cookie `domain:` option, `tld_length`, a hostname assembled
in code. A stock app has none of these.

Outside the repo, the new name needs all of the following. Most of it can be
done and tested **before the app knows the new name exists**, which keeps the
cutover itself to one commit:

- **DNS:** DNSSEC and nameservers at the registrar; a new Cloudflare zone.
- **Mail:** the mail provider's domain authentication; Cloudflare Email
  Routing, if the old domain receives mail.
- **Files:** the R2 custom domain, its CORS policy, and the Cloudflare rule that
  names the assets hostname.
- **reCAPTCHA:** the site key's domain list. This is the one most likely to be
  forgotten. reCAPTCHA v3 rejects tokens from an unlisted domain, and
  `RecaptchaVerifier` fails closed, so signup and sign-in refuse everyone on
  the new domain while nothing else looks wrong.
- **Monitoring:** the BetterStack uptime monitors on `/up` and `/up/jobs`, which
  check the old URL.

Unaffected:

- **The Hetzner firewall:** it filters by IP.
- **The database, the GitHub secrets, and the SMTP key:** none holds the
  domain.
- **Action Cable:** it defaults to same-origin.
- **`bin/check-origin-firewall`:** it reads `proxy.host` from `deploy.yml`, so
  it follows the change by itself.

## Order of work

### 1. Turn DNSSEC off at the new domain's current DNS host, first

A domain bought from a registrar that also hosts its DNS (Squarespace, for
instance) is often signed already. If the nameservers move while the registry
still publishes the old DS record, every validating resolver — 1.1.1.1 and
8.8.8.8 included — answers SERVFAIL for the domain: the registry says the zone
is signed, and the new nameservers return unsigned answers.

**Plan for up to two days.** Turning DNSSEC off at the registrar doesn't remove
the DS record. The registrar has to ask the registry (`.net`, `.com`, ...) to
remove it, in its own time: up to 48 hours by Squarespace's account. On the
project above the DS record was still there about four hours later and gone
when checked again after 48. The DS record's TTL (typically an hour) doesn't
predict this; it only governs how long resolvers cache the record once the
registry has dropped it.

Turn it off before anything else, and check the registry itself rather than a
resolver's cache:

```bash
# One of the TLD's own servers; empty output means the DS record is gone.
dig @"$(dig NS net. +short | head -1)" DS new.tld +norec +short   # use new.tld's TLD
```

Confirm auto-renew is on for **both** domains. The redirect from the old one
works only as long as you still own it.

**What can be done while waiting** — none of it depends on the nameservers:

- § 2: create the Cloudflare zone and its records. The zone sits at Pending.
- § 3: add the sending subdomain at the mail provider and copy its records into
  the new zone. Don't click Authenticate yet. Email Routing may refuse to
  enable on a Pending zone; if so, come back to it after § 5.
- § 4, first half: read what the assigned nameservers will serve.
- § 6: add the new origin to the R2 CORS policy. The custom domain waits.
- § 8: add the new domain to the reCAPTCHA site key.
- § 9: build the old zone's redirect rule as a Draft.
- § 10: write the code change on a branch and get the specs passing. Don't
  merge it.

**What waits for the DS record to be gone:** switching the nameservers (§ 4,
second half); everything that needs the zone Active — its settings and the
`www` redirect (§ 5), Cloudflare's edge certificate, the R2 custom domain (§ 6),
the mail provider's Authenticate check and test send (§ 7), turning DNSSEC
back on; and the cutover itself.

In practice the waiting-period work takes an afternoon, and the rest is a
second session about two days later.

### 2. Build the Cloudflare zone

- **Add the domain on the Free plan.** Delete everything Cloudflare imports
  from the old DNS host: parking A records, a `www` CNAME to the registrar's
  site builder, `_domainconnect`.
- **Create `@` and `www` A records pointing at the VM, proxied from the
  start.** First-time setup starts them DNS-only so Let's Encrypt can reach the
  VM directly; here the firewall already admits only Cloudflare, so a DNS-only
  record would send browsers and Let's Encrypt straight to a VM that drops
  them. kamal-proxy's certificate challenge gets through Cloudflare as long as
  **Always Use HTTPS** is off (§ 5).
- The new zone got the same two Cloudflare nameservers as the account's other
  zone (2026-10-03).

### 3. Mail records, while the zone is still Pending

- **Add the sending subdomain** (`mail.new.tld`) on the provider's domain page.
  Copy every record it lists (verification TXT, DKIM, DMARC) into the new zone,
  each one **DNS-only**: a proxied DKIM CNAME answers with Cloudflare's address
  instead of the provider's signing host.
- **Don't click the provider's Authenticate button yet.** Public DNS still
  points at the old host.
- **If the old domain receives mail through Email Routing,** list the old
  zone's routing rules and recreate them. Two traps, both in the `rails-stack`
  skill's `references/configuration.md` § "Receiving mail with Cloudflare Email
  Routing": each subdomain has to be enabled for Routing separately, and each
  **full address** needs its own rule — a rule for `name@new.tld` doesn't cover
  `name@mail.new.tld`. Leave one SPF record per name.

### 4. Check the zone, then move the nameservers

Cloudflare's assigned nameservers answer for the zone before the switch, so
read what they will serve:

```bash
NS=<assigned>.ns.cloudflare.com
while read -r name type; do echo "--- $name $type"; dig @$NS "$name" "$type" +short; done <<'EOF'
new.tld A
www.new.tld A
mail.new.tld TXT
_dmarc.mail.new.tld TXT
EOF
```

Add a line for each DKIM record the provider listed (`<selector>._domainkey.mail.new.tld CNAME`
or `TXT`). `dig` needs the name and type as separate arguments: quoting them
as one string asks for a hostname containing a space and returns nothing,
which looks like an empty zone. So does `ANY`, which Cloudflare answers with
`HINFO "RFC8482"`.

When the registry's DS record is gone (§ 1), set the registrar's nameservers to
the two Cloudflare ones.

### 5. Confirm the zone is Active, then match the old zone's settings

The dashboard's domain list shows Active or Pending. Two outside signs say the
same: `dig new.tld` returns Cloudflare addresses rather than the VM's, and
Cloudflare's edge serves its own certificate for the name:

```bash
echo | openssl s_client -connect new.tld:443 -servername new.tld 2>/dev/null \
  | openssl x509 -noout -issuer -ext subjectAltName
```

On 2026-10-03 that was a Let's Encrypt certificate covering `new.tld` and
`*.new.tld`. At this point `https://new.tld` returns 525 and `http://new.tld`
returns 404, because kamal-proxy has no route or certificate for the name yet.
That is expected until the cutover.

Open the old and new zones side by side and copy the old zone's settings:

- **SSL/TLS mode Full (strict).** A new zone may start on Full or Automatic.
- **Edge Certificates:** minimum TLS 1.2, and **Always Use HTTPS off**, so
  kamal-proxy's HTTP-01 certificate challenge can get through.
- **Email Address Obfuscation off.** It's on by default, and rewrites
  addresses in pages.
- **The cache rule** that bypasses the cache when a session cookie is present.
- **Any WAF, rate-limit, Bot Fight Mode or Transform rules.** The custom rule
  that guards the bucket names the assets hostname, so it needs the new one: § 6.
- **The `www` → apex redirect.** Build it by hand: **If**
  `http.host eq "www.new.tld"`; **Then** a **Dynamic** redirect to
  `concat("https://new.tld", http.request.uri.path)`, 301, preserve query
  string. It has to be Dynamic — a Static redirect doesn't evaluate
  `concat()` — and Cloudflare's "Redirect from WWW to root" template matched
  only `https://www.*` on 2026-10-03, leaving `http://www.` to 404. Check both
  schemes; each should return 301 to `https://new.tld/x?y=1`:

  ```bash
  curl -sS -o /dev/null -w '%{http_code} %{redirect_url}\n' 'http://www.new.tld/x?y=1'
  curl -sS -o /dev/null -w '%{http_code} %{redirect_url}\n' 'https://www.new.tld/x?y=1'
  ```

- **DNSSEC:** enable it in the new zone and publish the DS record it shows at
  the registrar. On 2026-10-03 the new zone's DS record had the same key tag
  and algorithm as the account's other zone (2371, algorithm 13) — not a
  copy-paste mistake. Resolvers validated it (`dig +dnssec` shows the `ad`
  flag) within minutes, while the dashboard still said "pending… up to an
  hour".

One setting that looks relevant isn't: **SSL/TLS → Configuration → Origin
connection** sets the minimum TLS version Cloudflare uses to reach the origin,
not what visitors use. kamal-proxy is a Go server, which already refuses
anything below TLS 1.2, so match the old zone and move on.

### 6. R2

- **First, create the custom rule that guards the bucket in the new zone, with
  `assets.new.tld` in it.** The `r2-upload` skill has its text (§ "What the
  public can read"). Without it, the new hostname serves everything in the
  bucket.
- **Bucket → Settings → Custom Domains → add `assets.new.tld`.** This creates
  the DNS record too.
- **Add `https://new.tld` to the CORS policy's `AllowedOrigins`.** Keep the old
  origin until § 12.
- **The development bucket needs nothing.** It serves from its `r2.dev`
  address.

An empty production bucket can still be checked. On the new host,
`/backups/0/x.tar.gz` should return 403. Then request a missing key under
`/sector-animations/`, the one folder the rule allows, from
both the old and new asset hosts with an `Origin: https://new.tld` header: both
should return the same 404, with `access-control-allow-origin: https://new.tld`.
An `OPTIONS` preflight to each should return 204.

### 7. Authenticate mail and send a real message

Click Authenticate on the provider's domain page. Then send through the app's
own settings from `kamal console` — from the VM, which matters when the
provider's SMTP key is restricted to the VM's IP:

```ruby
# Rails 8.1 has no class-level ActionMailer::Base.mail; build it with the mail gem.
m = Mail.new(from: "App <no-reply@mail.new.tld>", to: "you@example.com",
             subject: "new.tld DKIM test", body: "test")
m.delivery_method(:smtp, ActionMailer::Base.smtp_settings)
m.deliver
```

In Gmail's "Show original", look for **DKIM PASS with domain mail.new.tld** and
**DMARC PASS**. Then send mail **to** each routed address from another account.

### 8. reCAPTCHA

Add `new.tld` to the site key's domain list. Keep the old one until § 12.

### 9. Prepare the old domain's redirect, switched off

In the **old** zone, create a redirect rule and save it as a Draft (the rule
list then shows it as Disabled):

- **If:** `http.host in {"old.tld" "www.old.tld"}`
- **Then:** Dynamic, `concat("https://new.tld", http.request.uri.path)`, 301,
  preserve query string.

Match the apex and `www` by name. A wildcard such as `*old.tld/*` also catches
`assets.old.tld` and sends file requests to the new site's home page. Keeping
the path is what keeps the links in already-sent password-reset and
verification emails working.

The old zone's `@` and `www` records must stay **proxied**, pointing at the VM:
a redirect rule runs only on traffic passing through Cloudflare.

### 10. Cutover: one commit

Change every occurrence from "What has to change", then run the specs and the
linter. Add one sentence to `CLAUDE.md` saying the old zone is kept only as a
redirect (and for Email Routing, if it has any), so nobody deletes it as dead.
Push.

kamal-proxy serves one host, so from the moment the deploy finishes until the
redirect is switched on, the old domain gets 404s. When CI goes green, enable
the § 9 rule and delete the old zone's own `www` rule (otherwise
`www.old.tld` takes two hops).

That brief outage is the price of a single deploy. If it isn't acceptable,
Kamal 2's `proxy.hosts:` (a list) lets kamal-proxy serve both names: list both
there and in `config.hosts`, deploy, switch the redirect on, then deploy again
with only the new name.

Once CI is green, replace both uptime monitors too, the one on `/up` and the one
on `/up/jobs`: in BetterStack's monitor list
(`https://incidents.betterstack.com/team/<team-id>/monitors` as of 2026-10-03),
delete each one for the old URL and create it for the new URL. Left alone, they
keep checking a name that only redirects, which says nothing about whether the
app is up.

What the cutover does on its own:

- **The first HTTPS request to the new name can return a Cloudflare 525**
  while kamal-proxy gets its Let's Encrypt certificate. Retry after a few
  seconds.
- **Everyone is signed out.** Session cookies belong to one host, and the new
  name starts with none.
- **Accessories keep their old env.** `kamal deploy` doesn't touch them, so an
  address in an accessory's `env:` changes only when that accessory is
  rebooted.

### 11. Verify

- **Pages:** curl `/` and `/up` on the new name. The old apex and `www` should
  return 301 with the path and query kept, and `assets.old.tld` should still
  serve files rather than redirect.
- **Firewall:** `dotenv bin/check-origin-firewall` exits 0.
- **In a browser:** assets load, Action Cable connects, sign-in works, and a
  password reset works end to end, using the link from the new email.
- **Monitoring:** Sentry and BetterStack show no new errors (`SKILL.md`
  § "Post-Deploy Verification").

### 12. Clean up, once the new name has worked for a while

- **Remove the old origin from the R2 CORS policy and from the reCAPTCHA domain
  list.**
- **Detach `assets.old.tld` from the bucket.** Check nothing still links to it
  first.
- **Remove the old sending subdomain from the mail provider** and delete its
  DNS records.
- **Keep the old zone and its Email Routing.**
