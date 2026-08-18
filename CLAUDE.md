# CLAUDE.md

## Quick Commands

```bash
bin/dev                                              # Start dev server (Puma + dartsass:watch)
bundle exec rake rspec:claude                        # Run all specs (use this, not bare rspec — logs output, captures seed, skips coverage)
bundle exec rake rspec:claude ARGS="spec/path.rb"    # Run one file
bundle exec rake rspec:claude ARGS="--seed 1234"     # Replay a specific seed
bin/rubocop                                          # Lint
bin/rubocop -a                                       # Lint with autocorrect
bin/brakeman                                         # Security scan
```

For the full testing workflow (ordering-dependent failure methodology, factories, RSpec gotchas), load the `rails-testing` skill. For Turbo/Capybara/system-spec patterns, also load `rails-turbo`.

## /rails-setup scratchpad — DELETE AFTER LAUNCH

> **Claude, read this before doing anything else in this session.**
> This project is being set up via the `rails-setup` skill.
>
> - **Status: Phases 0-5 complete. Phase 6 (verify + handoff) in
>   progress — smoke tests done, three defects found and fixed,
>   awaiting a deploy to confirm the fixes in production.**
>   The site is live at https://playempire.org/ behind Cloudflare, and
>   `git push origin main` now runs CI and deploys through Kamal
>   end to end — verified green on 2026-08-18 (run 32137029625, `9052da6`).
> - **Outstanding before Phase 6 closes:**
>   - Deploy the three Phase 6 fixes, then re-run the production R2
>     upload check (see Phase 6 progress below).
>   - Steps still needing the user: a real test email through Brevo,
>     confirming BetterStack shows the app's logs, Sentry alert rules,
>     and D6.1 (frontend aesthetic).
>   - Phase 5 step 3, branch protection: optional, needs GitHub Team.
> - When the user says "let's continue" or similar, resume at the
>   Status step. Don't restart from Phase 1.
> - When the user asks anything setup-adjacent ("why doesn't X
>   work?", "where do env vars come from?", "is feature Y wired
>   up?"), check the Decisions log and Phase progress below first —
>   many things aren't wired up yet, and the answer often is "we
>   haven't reached that phase."

### Detected environment

- Project name (CamelCase): Playempire
- Project name (snake_case): playempire
- Project name (kebab-case): playempire
- Project name (Title Case): Playempire
- Host OS / arch: macOS 26.5.2 / arm64 (`Darwin arm64`)
- Ruby: 4.0.5 via rbenv (already installed, matches `.ruby-version`)
- Docker: Rancher Desktop (docker 29.5.3-rd, context `rancher-desktop`)
- Postgres host port: 5435
- Postgres container: `playempire-postgres-dev`, volume `playempire-pgdata`
- libvips: 8.18.4 (already installed via Homebrew)

### Decisions (durable — fold into CLAUDE.md proper at end of setup)

- Project description (D0.3):
  > A port, to a modern Rails website, of the 50-year-old real-time
  > multiplayer computer strategy game Empire.
- Fit caveats (D0.3): fits rails-base's shape, with one real-time
  caveat. The world advances on a **medium tick — roughly seconds per
  tick**, with players expecting to see it move without refreshing.
  - Action Cable runs on Solid Cable, which stores every broadcast as a
    row in the primary database (Neon, us-east-1) and finds it by
    polling. Adequate to launch; it is the first piece this project will
    outgrow. When broadcast latency or write volume becomes the limit,
    move Action Cable to Redis or AnyCable — see the `rails-stack`
    skill's scaling section.
  - Solid Cache is not an escape hatch for hot game state: it lives in
    the same Neon database, so reading through it is the same network
    round-trip.
  - Neon autosuspends idle compute. A continuously-ticking game keeps it
    awake, so budget for a paid plan (already noted in
    `docs/PROJECT_ADR.md`).
- Homepage controller (D0.4): HomepageController
- API-only project (D0.5)? no — full-stack Rails, server-rendered views
  plus Hotwire. Turbo Streams over Action Cable is how the board updates
  between ticks.
- Devcontainers (D0.6)? no — develop on the host directly
- Ruby version manager: rbenv (already installed; no D1.2 prompt needed)
- Docker provider: Rancher Desktop (already installed)
- Postgres setup: docker `pgvector/pgvector:pg18`, port 5435
- Postgres major version: 18 (`StrongMigrations.target_version = 18`)
- gh CLI installed? yes — 2.96.0, authenticated as jamiemccarthy
- Image variant processor (D1.7): vips (libvips 8.18.4 already installed)
- Services in use (D2.1): all eight defaults — Hetzner, Neon, Cloudflare,
  Sentry, BetterStack, Brevo, R2, ghcr.io. No opt-outs.
- Email provider (D2.2): **Brevo**, not Resend. `gem "resend"` and its
  initializer are removed; Action Mailer talks SMTP natively. Secrets are
  `BREVO_SMTP_KEY` and `BREVO_SMTP_LOGIN` (the login is an auto-assigned
  `<numeric-id>@smtp-brevo.com`, not the signup email). `production.rb` gets
  the `smtp_settings` block in Phase 3.
- OpenTelemetry (Phase 3 step 10): **skipped** — logs only, one
  BetterStack source. The free tier is 1 GB/month and this project polls
  continuously (Solid Queue for jobs, Solid Cable for broadcasts, on a
  fixed interval, even with zero players), so polling spans alone would
  exhaust it in days. Two consequences:
  - **Phase 3 step 12 does not apply.** Leave the `config/queue.yml`
    polling intervals at the Rails defaults. That step only exists to fit
    OTel volume under the free tier, and slowing the pollers with no spans
    to save just adds job latency.
  - The drift-audit row for "Skip BetterStack" still does not apply —
    BetterStack itself is in use, only its OTel half is not. Grep for
    `OTEL_` / `opentelemetry` leftovers, not `betterstack`.
- AI features: none. The `ANTHROPIC_API_KEY` / `CLOUDFLARE_GATEWAY_ID` /
  `CF_AIG_*` plumbing was stripped from `.env.example`, `ci.yml`, and
  `deploy.yml`. `CLOUDFLARE_ACCOUNT_ID` stays — R2 needs it.
- Frontend aesthetic (D6.1): **dark futurist / terminal** (chosen
  2026-08-18) — near-black background, sharp sans, a saturated accent,
  monospaced UI labels. Picked for the fit with Empire's origin as a
  terminal game, and because a dense strategy map reads better on a dark
  background than a light one.

### Decisions (ephemeral — discarded with this scratchpad)

(empty)

### Human-supplied facts

(Gathered during Phase 2 — service signups.)

- App name (Kamal `service:`): playempire
- Domain: playempire.org
- Hetzner VM IP: 192.0.2.1 (verified: netname CLOUD-NBG1, Hetzner
  Online GmbH, DE). Ubuntu 26.04 LTS, x86_64, 3.7 GB RAM, 38 GB disk.
  Deploy key authenticates as root. Firewall passes 22/80/443.
- Hetzner location: **Nuremberg (nbg1)** — NOT Ashburn, which is the
  rails-setup default. Server type CX23, $6.49/mo, 2 vCPU / 4 GB / 20 TB.
- Neon region: **aws-eu-central-1 (Frankfurt)** — paired with Nuremberg,
  ~300km apart, so the app-to-database hop stays ~5-8ms.
- SSH key name: id_playempire_production_deploy (private key in 1Password)
- DNS (registrar Squarespace, still authoritative until the Phase 4
  Cloudflare cutover): `A playempire.org` and `A www.playempire.org`
  both point to 192.0.2.1 and have propagated. The four Squarespace
  parking A records, the `www` CNAME, and the `_domainconnect` CNAME are
  deleted. The apex `TXT "v=spf1 -all"` is kept on purpose: the bare apex
  never sends mail, so declaring that blocks spoofing. It does not affect
  Brevo — SPF has no inheritance, so an apex record says nothing about the
  `mail.` subdomain. Adding an apex DMARC record later would be different:
  DMARC *does* cover subdomains unless `sp=` overrides it, so an apex
  policy would start applying to mail.playempire.org.
- Brevo sending domain: **mail.playempire.org**, verified and
  authenticated 2026-08-17. Four DNS records live and validated by
  Brevo: `mail TXT brevo-code:...`, `brevo1._domainkey` and
  `brevo2._domainkey` CNAMEs to `b{1,2}.mail-playempire-org.dkim.brevo.com`,
  and `_dmarc.mail TXT v=DMARC1; p=none; rua=mailto:rua@dmarc.brevo.com`.
  No SPF record is needed: Brevo's own bounce domain carries the envelope
  sender, and the DKIM signature on mail.playempire.org is what aligns
  DMARC. Mail must therefore be sent **From an address at
  `mail.playempire.org`** — the apex has no DMARC policy and no
  authentication of its own.
- Brevo SMTP credentials: in 1Password. `BREVO_SMTP_LOGIN` is the
  auto-assigned `<numeric-id>@smtp-brevo.com` address (read it back any
  time from the account API — it is not the signup email);
  `BREVO_SMTP_KEY` is shown once at creation and is stored nowhere else.
  Relay is `smtp-relay.brevo.com:587`. The key is restricted to the VM's
  IP, so a real SMTP send from anywhere but 192.0.2.1 is rejected —
  local dev delivers to letter_opener and never reaches Brevo.
- Brevo plan: free tier, **300 emails/day**, a hard cap rather than a
  throttle. Enough for signup and password-reset mail; per-tick email
  notifications would blow through it.
- GitHub username: jamiemccarthy
- ghcr.io image: ghcr.io/jamiemccarthy/playempire
- ghcr.io tokens: **two classic PATs**, not one rotated in place.
  - **Laptop, 30-day**, `write:packages` + `read:packages` → pasted into
    `.kamal/secrets` as `KAMAL_REGISTRY_PASSWORD`. Drives the Phase 4
    first push and the `kamal app logs / exec / console` commands. When it
    expires those commands fail at their pre-flight `docker login` with a
    `denied` that says nothing about expiry — worth a calendar reminder.
  - **VM, 1-year**, `read:packages` → logged in **directly on the VM**, so
    it persists in `/root/.docker/config.json`. This is the mechanism, not
    one option among several: the VM's ability to pull is a property of the
    VM, so the credential belongs on the VM.
    - Kamal has no slot for a VM-only pull credential. Whichever context
      runs `kamal` supplies `KAMAL_REGISTRY_PASSWORD` and Kamal uses that
      same value to `docker login` on each host; `ci.yml` supplies the
      ephemeral `GITHUB_TOKEN`, so between deploys the VM's stored
      credential is dead.
    - **What this protects is a pull that is not part of a deploy** —
      image pruned by Docker cleanup, `kamal app boot` on a rebuilt host,
      disaster recovery. A plain reboot is usually fine on its own: Docker
      restarts existing containers from the local image and needs no
      registry auth. These are all recovery situations, which is why the
      missing credential is expensive — it surfaces mid-outage as a
      registry `denied` that reads like a permissions bug.
    - Kamal's per-deploy login overwrites the stored credential, so a
      one-time SSH login silently degrades after the next deploy.
      **Phase 3 must add the re-login to `.kamal/hooks/post-deploy`**,
      which runs after deploy — per the skill's sustainability rule,
      anything not reapplied every deploy is lost. Phase 4 does the
      initial login. The hook runs in the deploying context, so the token
      must be in `.kamal/secrets` locally and a GitHub Actions environment
      secret for CI. It does **not** go in `env.secret` — the app
      container never needs it, only the host does.
    - Rejected: overriding `KAMAL_REGISTRY_PASSWORD` in `ci.yml` with a
      long-lived PAT (a security downgrade that still ties the VM's
      credential lifetime to deploy frequency), and doing nothing.
  - Both must be **classic** PATs. Fine-grained tokens do not authenticate
    against ghcr.io at all, whatever their permissions, and fail without a
    useful error.
- Sentry: org slug `mccarthy-consulting`, project slug `playempire`.
  `SENTRY_DSN` is in `.env` (Type-A — it ships in client code). The DSN's
  host carries the numeric org **ID** (`o4511257660096512`), which is not
  the org slug `.mcp.json` needs; the slug is the one in the dashboard URL.
  No test event has been sent yet — that is Phase 6.
- Neon: project `playempire`, database `playempire_production`,
  **aws-eu-central-1 (Frankfurt)**, **Postgres 18** — matching the dev
  container, so `StrongMigrations.target_version = 18` is correct as
  shipped. `vector` extension created. Both connection strings are in
  1Password: the pooled one (host contains `-pooler`) becomes
  `DATABASE_URL`, the direct one becomes `DATABASE_URL_NEON_UNPOOLED`.
  Migrations must use the unpooled URL — advisory locks are session-scoped
  and the pooler's transaction mode can release them on a different
  backend connection than acquired them.
- Neon compute never autosuspends here, from the first deploy and with
  zero players: Solid Queue polls for ready jobs and Solid Cable polls for
  broadcasts, both on a fixed interval. Budget a paid plan accordingly —
  this is not a "once the game gets busy" concern.
- Cloudflare account ID: f958fb8e938e87d8cb848449fbb54126 (Type-A, not a
  secret). Builds `AWS_ENDPOINT`:
  `https://f958fb8e938e87d8cb848449fbb54126.r2.cloudflarestorage.com`
- R2 buckets: **playempire-development-2 / playempire-production-2**, both
  created in the dashboard with Location set to **Western Europe (WEUR)**
  so they sit near the Nuremberg VM.
  - **Never create R2 buckets through the Cloudflare MCP.**
    `r2_bucket_create` takes only a name, so the bucket lands in whatever
    region is nearest the caller — Claude's infrastructure, i.e. ENAM.
  - **A location hint is honored only the first time a given name is
    used.** Deleting the bucket does not release the name: recreating it,
    with any hint, reuses the original region. That is why the `-1` names
    are unusable here — they are pinned to ENAM permanently. The numeric
    suffix in the naming convention is what makes a do-over possible.
  - The "Specify jurisdiction" option is a different feature. Choosing EU
    there changes the S3 endpoint to
    `<account-id>.eu.r2.cloudflarestorage.com` and needs a matching
    `AWS_ENDPOINT`; the plain location hint does not.
  - Both verified as WEUR after creation.
- R2 Public Development URLs (Type-A, used as `active_storage.asset_host`
  so browsers fetch files directly instead of through Rails):
  - dev: `https://pub-69910bfb3d0a4f9d8e8a0a9294129c72.r2.dev`
  - prod: `https://pub-45bdc6bf01af40cfae7890381579813f.r2.dev`
    (superseded by the `assets.playempire.org` custom domain in Phase 4)
  - Do not confuse these with the S3 API endpoint. `AWS_ENDPOINT` is the
    `<account-id>.r2.cloudflarestorage.com` form and is what `aws-sdk-s3`
    talks to; the `pub-*.r2.dev` form only serves files to browsers.
- R2 tokens: `playempire-production-2-hetzner` (account-level, prod bucket
  only, no expiry, IP-restricted to 192.0.2.1) and
  `playempire-development-2` (user-level, dev bucket only, 1 year, no IP
  restriction). Both key pairs in 1Password. The dev pair also lives in
  `.env`; the prod pair goes to `.kamal/secrets` and GitHub Actions
  secrets, never to `.env`.
  - Dev pair verified working 2026-08-17 by listing the dev bucket
    through `aws-sdk-s3` with the `.env` values — key pair, endpoint,
    and bucket name all agree.
- **Phase 3 must fix Active Storage.** `config/storage.yml` is still stock
  (no `cloudflare:` stanza) and `config/environments/production.rb:25` sets
  `config.active_storage.service = :local`, which writes uploads to the
  container filesystem and loses them on every deploy.
- Launch flag: <auto-derived at Phase 3 step 9>

### Phase 2 walkthrough progress

Done and verified:

- [x] Hetzner VM created, deploy key authenticates as root
- [x] Squarespace DNS: apex + `www` A records, parking records removed,
      Brevo records added, apex SPF kept (all confirmed by `dig` against
      the authoritative nameserver)
- [x] Brevo: `mail.playempire.org` verified and authenticated (confirmed
      through the Brevo API, all four records reporting status true);
      SMTP key generated, IP-restricted to the VM, stored in 1Password
- [x] Neon: project + database in Frankfurt on Postgres 18, `vector`
      extension created, both connection strings in 1Password
- [x] R2: `-2` buckets created, **confirmed WEUR**; Public Development
      URLs enabled; both API tokens in 1Password

- [x] **Cloudflare zone** added on the Free plan (user-confirmed
      2026-08-17). The registrar's nameservers are **not** repointed yet
      — that is Phase 4, after `kamal setup` has a certificate, so the
      zone is staged but not yet serving.

- [x] **Cloudflare zone records** — all seven verified 2026-08-17 by
      querying the zone's assigned nameservers directly, which reads
      what Cloudflare will serve after cutover without waiting for it:
      apex A, `www` A, apex SPF TXT, `mail` brevo-code TXT,
      `_dmarc.mail` TXT, and `brevo{1,2}._domainkey.mail` CNAMEs.
      Assigned nameservers: `elinore.ns.cloudflare.com`,
      `lars.ns.cloudflare.com`.
      - Both DKIM selectors live under **`mail.playempire.org`**, not the
        apex — `brevo1._domainkey.mail.playempire.org`. Querying the apex
        form returns nothing and looks like a missing record.
      - Both A records answer with the VM IP and both DKIM CNAMEs answer
        with Brevo's hostname verbatim, which is what proves they are
        grey cloud (DNS-only). An orange-clouded record answers with a
        Cloudflare edge address instead; for the DKIM CNAMEs that breaks
        signing, so they must stay grey permanently. The A records flip
        to orange in Phase 4.
      - The Cloudflare MCP tools cover R2/D1/KV/Workers only — there is
        no zone-listing tool, so the nameserver names have to come from
        the user.
      - `dig <name> ANY` against Cloudflare returns `HINFO "RFC8482"`
        rather than the records; query the specific type instead.

- [x] **Sentry**: project created, DSN in `.env`, `.mcp.json` written
      with both slugs. The MCP does not load until the session restarts
      — Phase 6 needs it to verify events, so restart before then or use
      the fallback path.

Remaining, in order:

- [x] **BetterStack**: Vector source created (logs only, no OTel source).
      The first source, created via the collector flow, was deleted — that
      invalidated the collector secret that had been exposed in a chat
      transcript.
      - Source name `playempire-production`, source id
        `playempire_production`
      - Ingesting host **`s2684633.eu-central-1a.betterstackdata.com`**
        (Type-A). Note this replaced `s2684472...` when the source was
        recreated — the host is per-source, not per-account.
      - Source token in `.kamal/secrets` and 1Password (Type-B, 24 chars)
      - **Vector is offered in the dashboard** under Platform → Logs →
        Vector. The collector is a separate, more prominent choice; see
        the Vector-vs-collector note below for why Vector is right here.
      - Verified 2026-08-17 from the laptop before installing anything: an
        authenticated POST to `https://<ingesting-host>/` returned **202**,
        and a deliberately wrong token returned **401**, so the 202 proves
        authentication rather than a permissive endpoint:
        ```
        TOKEN=$(grep '^BETTERSTACK_SOURCE_TOKEN=' .kamal/secrets | cut -d= -f2-)
        curl -sS -X POST "https://$HOST/" \
          -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
          -d '{"dt":"<UTC stamp>","message":"smoke test"}'
        ```
      Uptime monitor on `https://playempire.org/up` still to add — it will
      report down until Phase 4, so mute it or defer it.

      **Use Vector, not the Better Stack collector.** BetterStack offers
      both, and the dashboard's "Connect source" flow leads to the
      collector by default — an observability agent doing eBPF-based
      auto-instrumentation, needing kernel 5.14+, installed by Docker
      Compose with a **collector secret** (a different credential from the
      source token). Vector is still current and supported; verified
      2026-08-17 that `setup-vector/{docker,ubuntu,linux}/$SOURCE_TOKEN`
      and the `vector-yaml` endpoint all still return 200, so Phase 4
      step 4 works as shipped.
      Why Vector here:
      - `.kamal/hooks/post-deploy` drops kamal-proxy's constant port-80
        noise by editing `/etc/vector/vector.yaml` **by path**. Under the
        collector that file does not exist, the hook still exits cleanly,
        and the only symptom is the 1 GB/month allowance filling fast with
        nothing to connect it to.
      - Auto-instrumentation is exactly the trace and metric volume the
        logs-only decision above was made to avoid, on an app that polls
        forever at zero traffic.
      **Phase 4 must use the `docker` platform, not `ubuntu`** — despite
      the VM being Ubuntu. Verified 2026-08-17 by fetching both configs:
      - `vector-yaml/docker` (512 lines) collects container logs, Docker
        metrics, and host metrics. Exactly what a Kamal VM produces.
      - `vector-yaml/ubuntu` (1075 lines) adds file tailers for Apache,
        Nginx, PostgreSQL, MySQL, MongoDB, Redis, auth.log, and UFW, plus
        `apache_metrics` and `nginx_metrics` scrapers pointed at
        `127.0.0.1` every 30s. None of those services run here (Postgres
        is Neon, remote), so the two scrapers would fail ~5,700 times a
        day and Vector would forward its own failure noise to BetterStack,
        spending the 1 GB/month allowance on nothing.
      - `docker` is absent from the platform list at
        `https://betterstack.com/docs/logs/vector/`, but is genuinely
        valid: `vector-yaml/<invalid>` returns a "Not found" HTML page,
        while `vector-yaml/docker` returns a real config.
      - **The setup script does not validate the platform name** — it is a
        generic template. A typo downloads that HTML error page to
        `/etc/vector/vector.yaml` and Vector fails to start on unparseable
        config. Telemetry → Sources → New source → Logs & Metrics
      → Docker (this picks Vector as the forwarder). Source token is
      Type-B; the ingesting host is Type-A. Add an uptime monitor on
      `https://playempire.org/up`.
- [x] **ghcr.io PATs** — both created, both classic. The laptop token is
      in `.kamal/secrets` as `KAMAL_REGISTRY_PASSWORD` and was verified
      2026-08-17 by piping it to `docker login ghcr.io -u jamiemccarthy
      --password-stdin`, which returned `Login Succeeded`. The VM token
      is not logged in on the VM yet — Phase 4 does that, and Phase 3
      adds the re-login to `.kamal/hooks/post-deploy` so it survives
      later deploys. See the ghcr.io entry under Human-supplied facts
      for why there are two.

### Phase 3 record — what was configured

- **`config/deploy.yml`** written from the template: service `playempire`,
  image `jamiemccarthy/playempire` (the registry host is supplied by
  `registry.server`, so it is not repeated in `image:` or it doubles),
  server 192.0.2.1, proxy host playempire.org with SSL on.
  `env.clear` carries `AWS_BUCKET=playempire-production-2`,
  `SOLID_QUEUE_IN_PUMA=true`, and `THRUSTER_LOG_LEVEL=warn`.
- **`THRUSTER_LOG_LEVEL=warn` is not in the rails-base template** but the
  shipped post-deploy hook's comments assume it. Without it Thruster logs
  every request at info, which the 1 GB/month BetterStack allowance cannot
  absorb on a continuously-polled app.
- **`bin/docker-entrypoint` now runs `db:prepare` over
  `DATABASE_URL_NEON_UNPOOLED`**, falling back to the pooled URL when
  unset. It previously used the pooled URL, which is the exact case the
  unpooled secret exists to prevent: migration advisory locks are
  session-scoped and the pooler can release them on a different backend
  than took them.
- **`.github/workflows/ci.yml` was missing two secrets.**
  `DATABASE_URL_NEON_UNPOOLED` is in `env.secret` but CI never wrote it to
  the `.kamal/secrets` it generates, so the Phase 5 deploy would have
  failed on a missing secret. Added, along with `GHCR_VM_PULL_TOKEN`.
- **Active Storage uses R2 in development too**, not just production —
  dev points at `playempire-development-2` via `.env`. The stock comment
  claiming dev uses local disk was wrong once a dev bucket, dev token, and
  dev public URL all existed.
- **Production `asset_host` is the `pub-*.r2.dev` URL for now.** Phase 4
  step 7 swaps it for `assets.playempire.org` after attaching the custom
  domain. Setting the custom domain now would break asset URLs in the gap
  between `kamal setup` and that step.
- **`ApplicationMailer`'s `from:` is `no-reply@mail.playempire.org`.**
  Anything at the apex fails DMARC — only the `mail.` subdomain carries
  the DKIM records Brevo signs with.
- **Launch flag is `:f202608_launched`**, gate in `ApplicationController`.
  Root renders the coming-soon page; every other path 404s until the flag
  is enabled. `/up` is untouched by the gate because
  `Rails::HealthController` descends from `ActionController::Base`, not
  `ApplicationController` — covered by a spec so it stays that way.
- **The Cloudflare real-IP middleware is inserted and verified** directly
  before `ActionDispatch::RemoteIp`. It is load-bearing for rack-attack:
  without it every request carries a Cloudflare edge IP, so one visitor's
  burst would throttle everyone.
  - **It honors `CF-Connecting-IP` only when the connection's peer is a
    published Cloudflare address**, so it no longer depends on the Phase 4
    firewall rule being correct. Reaching the origin directly and setting
    the header no longer spoofs the client IP. Covered by
    `spec/middleware/cloudflare_real_ip_spec.rb`.
  - **The peer is the last entry of the incoming `X-Forwarded-For`**, which
    is the address kamal-proxy accepted the connection from. Earlier
    entries are client-supplied and prove nothing. `REMOTE_ADDR` is no use
    for this check — behind kamal-proxy it is the proxy's own container
    address and never a Cloudflare one, so gating on it would reject every
    request and silently lose all real client IPs.
  - Ranges are hardcoded from cloudflare.com/ips-v4 and /ips-v6, fetched
    2026-08-17. They change rarely; re-check if edge addresses start
    showing up as client IPs.

### Correction to the Phase 3 record (found 2026-08-18)

- **`SENTRY_DSN` was NOT actually satisfied at the end of Phase 3.** The
  name was present in `.kamal/secrets` but its value was empty, and the
  Phase 3 check only confirmed the name. Production therefore ran from
  first deploy until 2026-08-18 with `SENTRY_DSN` empty — verified in the
  running container with `kamal app exec` returning `dsn_len=0` — so no
  errors were reported to Sentry at all.
- Fixed by copying the value from `.env` (one Sentry project serves both
  environments; sentry-rails separates them by environment tag), then
  `kamal app boot` to reload the container env. Re-verified: `dsn_len=95`.
- **Lesson for the remaining phases: check secret *values*, not just that
  the name exists.** Kamal only requires the name to be present, so an
  empty value passes every structural check and fails silently at runtime.

### Carried into Phase 4

- **Paste the VM's 1-year `read:packages` PAT into `GHCR_VM_PULL_TOKEN`
  in `.kamal/secrets`.** It is currently blank. The post-deploy hook
  warns loudly and continues rather than failing the deploy, so an empty
  value will not stop a deploy — it will quietly leave the VM unable to
  pull on its own, which only surfaces mid-outage.
- Phase 4 step 7: swap production `active_storage.asset_host` to
  `https://assets.playempire.org` once the custom domain is attached.
- Phase 5 needs two GitHub Actions environment secrets beyond the
  documented list: `DATABASE_URL_NEON_UNPOOLED` and `GHCR_VM_PULL_TOKEN`.
- Still outstanding from Phase 2: the BetterStack uptime monitor on
  `https://playempire.org/up`.
- **Verify the real client IP end to end during Phase 6.** The
  middleware's peer check rests on kamal-proxy appending the peer to
  `X-Forwarded-For`, which is documented behavior but unverified against a
  running stack. If it turns out wrong, the failure is silent and
  one-directional: no spoofing becomes possible, but every visitor shares
  one rate-limit bucket. Hit the site from a known address and confirm the
  logged `remote_addr` matches it — not a Cloudflare edge address, and not
  a `172.x` container address.
- `/rate_limited` still has no route or view. Note the interaction with
  the new launch gate: a throttled visitor is redirected there and, while
  the flag is off, the gate turns that into a 404. Fix both together,
  most naturally alongside the `rails-authentication` work.

### Phase 4 progress

- [x] **Step 1 — DNS verified.** Apex and `www` both answer
      192.0.2.1 from 1.1.1.1.
- [x] **Step 2 — preflight.** SSH as root works, VM is Ubuntu 26.04
      x86_64, laptop PAT carries `write:packages` (plus `repo`, broader
      than the scratchpad recorded — Phase 5 rotation drops both), VM
      pull token is `read:packages` only, tree clean at `5aa6bad`.
- [x] **Step 3 — `kamal setup` (2026-08-17).** The site is live at
      **https://playempire.org/** with a Let's Encrypt certificate valid
      to 2026-11-16. Verified: root serves the coming-soon page, an
      arbitrary path 404s, `/up` returns 200, HTTP 301s to HTTPS, and
      Solid Queue's supervisor / worker / dispatcher / scheduler all boot
      inside Puma — which also proves the Neon connection, since they
      poll it.
  - **`kamal setup` exits 1 on a first run even when everything works.**
    The post-deploy hook patches Vector's config, but Vector is not
    installed until step 4, so the hook died on the missing file and
    Kamal reported `HookError` after a fully successful deploy. Fixed in
    `.kamal/hooks/post-deploy` — it now skips the patch when
    `/etc/vector/vector.yaml` is absent. Written up for upstream.
  - **Two-minute command limits kill it.** The run takes ~10 minutes
    (602 s of deploy plus build). Both the interactive `!` prefix and a
    plain trailing `&` get killed; a killed run leaves a stale lock at
    `/root/.kamal/lock-playempire` that blocks the retry with an error
    that never mentions the kill. `kamal lock release` clears it — safe
    whenever no `kamal` process is running.
  - Resolved by adding `"Bash(bundle exec kamal:*)"` to
    `.claude/settings.local.json`, so Claude runs it backgrounded.
- [x] **Step 4 — Vector installed (2026-08-17).** `docker` platform, as
      Phase 2 determined. Setup script verified to be a real bash script
      before running, since an invalid platform name silently returns an
      HTML error page. Vector is `active`, in the `docker` group, watching
      container logs, and shipping to
      `s2684633.eu-central-1a.betterstackdata.com`. The post-deploy hook
      then patched in the kamal-proxy port-80 filter and restarted it
      cleanly (exit 0).
  - **The VM can now pull from ghcr.io on its own** — verified with a
      direct `docker pull` on the host, which is the recovery path the
      second token exists for.

**Step 5 — nameserver cutover done (2026-08-18).** The domain now
delegates to `elinore.ns.cloudflare.com` / `lars.ns.cloudflare.com`, the DS
record is gone from the `.org` registry, all four public resolvers tested
return NOERROR, and the site serves 200 over HTTPS. **Proxying is now live** (2026-08-18): the zone
went Active, apex and `www` answer with Cloudflare edge addresses
(104.21.88.12 / 172.67.171.237), requests carry `cf-ray` and
`server: cloudflare`, and the edge serves a Google Trust Services
certificate while the origin keeps its Let's Encrypt one. **Full (strict)
is confirmed working** — a validation failure would return 526, not 200.
The Cloudflare zone stayed `Pending` for a while after the nameservers were
correct; the orange toggle has no effect until the zone goes Active, which
looks exactly like the toggle not saving.

**Real client IP verified end to end.** A request through the edge logs the
true client address, and a forged `CF-Connecting-IP` sent directly to the
origin is rejected — so the middleware's peer check and its
last-entry-of-X-Forwarded-For assumption are both confirmed against real
infrastructure, not just specs.

**DNSSEC is back on and validating (2026-08-18).** Enabled at Cloudflare
(DNS → Settings), DS published at Squarespace via
`account.squarespace.com/domains/managed/playempire.org/dns/dnssec` — a
page separate from the DNS records editor, documented under "Adding
third-party DNSSEC protection". The registry DS key tag moved from 64774
(Squarespace) to 2371 (Cloudflare). Verified with the `ad` flag set on
answers from both 1.1.1.1 and 8.8.8.8, plus `dnssec-failed.org` returning
SERVFAIL from the same resolver as a control that validation is real.

**Cache-bypass rule**: bypass when `http.cookie contains "session_id" or
http.cookie contains "_playempire_session"`, **excluding**
`/assets/`. The exclusion is load-bearing — Rails sets the session cookie
at `path=/` on anonymous first visits (the CSRF token lives in the
session), so without it every returning visitor loses edge caching on CSS
and JS, verified as a real HIT today. Digest-stamped asset filenames make
caching them safe regardless of session.

- [x] **Step 6 — Hetzner firewall locked down (2026-08-18).** Ports 80 and
      443 now accept only Cloudflare's ranges; 22 stays open to any, since
      GitHub Actions runner IPs change daily. Verified from off-network:
      direct connections to the origin on both 80 and 443 time out, the
      site still answers 200 through the edge, and SSH still works. Port 80
      must stay open **to Cloudflare** rather than closed — Let's Encrypt
      renewal traverses the proxy, so closing it breaks renewal about 60
      days later, long after the change that caused it.

**The outage it caused, for the record (~25 min).** DNSSEC was
enabled at Squarespace. Disabling it stopped zone signing immediately, but
the DS record stays published at the `.org` registry until separately
removed, so validating resolvers see a signed delegation serving unsigned
answers and return SERVFAIL. Diagnosis: `dig @1.1.1.1 playempire.org A`
gives SERVFAIL while `dig +cd @1.1.1.1 playempire.org A +short` resolves —
that pairing is the DNSSEC signature. The origin itself is healthy
throughout (`curl --resolve playempire.org:443:192.0.2.1` → 200).
Fix is to remove the DS record at the registrar; DS TTL is 3600, so
recovery is about an hour after the registry updates. Re-enable DNSSEC from
Cloudflare once the zone is active. Written up in
`working/rails-base-dnssec-breaks-nameserver-cutover.md`.

- [ ] **Step 5 — move DNS to Cloudflare.** Repoint the registrar's
      nameservers to `elinore.ns.cloudflare.com` / `lars.ns.cloudflare.com`,
      confirm the site still works grey-cloud, then flip apex and `www` to
      orange and set SSL/TLS to **Full (strict)**. The DKIM CNAMEs must
      stay grey permanently.
- [ ] **Step 6 — tighten the Hetzner firewall** to Cloudflare ranges on
      80 and 443. Must come after step 5: while records are grey-cloud,
      traffic reaches the VM directly and locking the ports would break
      the site and Let's Encrypt renewal both.
- [x] **Step 7 — R2 custom domain (2026-08-18).** `assets.playempire.org`
      attached to `playempire-production-2`, minimum TLS 1.2 to match the
      apex. Verified: HTTP/2 through Cloudflare, TLS 1.3 negotiated with a
      valid certificate, TLS 1.1 refused, 404 at `/` (correct — no object
      by that name). `production.rb`'s `active_storage.asset_host` now
      points at it, replacing the `pub-*.r2.dev` URL.
      - Set the assets subdomain's minimum TLS to match the apex, not
        higher. A stricter floor there means a client that can do 1.2 but
        not 1.3 loads the page and then silently fails to fetch images and
        fonts — a per-resource failure that looks like a broken asset
        pipeline rather than a TLS policy.
- [x] Step 8 — R2 CORS: skipped, nothing fetches assets from JavaScript.
      `<img>` tags do not trigger CORS.
- [x] **BetterStack uptime monitor** on `https://playempire.org/up`
      (2026-08-18), the last item carried over from Phase 2:
      https://uptime.betterstack.com/team/t147098/monitors/4827409

### Phase progress

- [x] Phase 0: Preflight (foundational decisions, scratchpad init) (2026-08-16)
- [x] Phase 1: Local bootstrap (2026-08-16)
- [x] Phase 2: Service signups (2026-08-17). Drift audit clean at close.
      One item deferred: the BetterStack uptime monitor on
      `https://playempire.org/up`, which cannot pass until Phase 4 puts a
      site there. Add it at the end of Phase 4.
- [x] Phase 3: Production configuration (2026-08-17). Drift audit clean
      at close. Production environment verified to eager-load with dummy
      credentials, so the Docker precompile step has already been proven
      locally rather than 5 minutes into a build.
- [x] Phase 4: DNS + SSL + kamal setup (2026-08-18). Site live at
      https://playempire.org/ behind Cloudflare with Full (strict), origin
      firewalled to Cloudflare ranges, DNSSEC validating, logs to
      BetterStack, errors to Sentry, uptime monitored. Drift audit clean at
      close.
- [x] Phase 5: CI/CD via GitHub Actions (2026-08-18). Steps 1-6 done: all eleven
      environment secrets provisioned 2026-08-18 and cross-checked against
      `ci.yml` (the nine documented, plus `DATABASE_URL_NEON_UNPOOLED` and
      `GHCR_VM_PULL_TOKEN`). `KAMAL_REGISTRY_PASSWORD` is deliberately
      absent — CI pushes with the built-in `GITHUB_TOKEN`. ghcr.io package
      associated with the repo (step 4, done). **First push (`a38f2d6`)
      failed at `lint`**: `zeitwerk:check` runs with
      `RAILS_ENV=development`, development's Active Storage points at R2,
      and CI has no `.env` — so `aws-sdk-s3` raised `missing required
      option :name` on the empty bucket. Fixed by adding dummy `AWS_*` and
      `CLOUDFLARE_ACCOUNT_ID` values to that step, the same treatment the
      Dockerfile gives `assets:precompile`. Reproduce this class of bug
      locally with `AWS_BUCKET= RAILS_ENV=development
      SECRET_KEY_BASE_DUMMY=1 bin/rails zeitwerk:check` — it passes on a
      developer machine otherwise, because dotenv supplies `.env`.
      **Second push (`9052da6`) went green through deploy** — all six jobs,
      including the first ghcr.io push from Actions rather than the laptop.
      Verified in production: container running `9052da6`, site and `/up`
      both 200, and `active_storage.asset_host` now reporting
      `https://assets.playempire.org` from inside the container.
      - **Kamal only prints post-deploy hook output on failure**, so a
        silent hook in a green run means it succeeded.
      - **Any laptop `kamal app exec/logs/version` overwrites the VM's
        ghcr.io credential** with the laptop token, because each does a
        defensive `docker login` on the host first. Verified by hashing the
        stored token: right after the CI deploy the VM held the laptop
        token, purely because two `kamal app` commands were used to check
        the deploy. Restore with
        `KAMAL_HOSTS=192.0.2.1 .kamal/hooks/post-deploy`, and check the
        credential *before* running any `kamal app` command or the check
        measures the wrong token. Identify which token is on the box by
        comparing SHA-256 prefixes rather than printing values.
      - **Step 6, token hygiene, done (2026-08-18): one ghcr.io token, not
        two.** `KAMAL_REGISTRY_PASSWORD` now holds the same 1-year
        `read:packages` token as `GHCR_VM_PULL_TOKEN`; the old laptop PAT
        (`repo` + `write:packages`) is deleted. Verified by hashing both
        entries to the same value, confirming the token's only scope is
        `read:packages`, and checking the VM's stored credential now hashes
        to that same token and can still pull.
        - This makes the credential overwrite above a no-op: a laptop
          `kamal app *` command writes back an identical value, so the VM
          can no longer be left holding a shorter-lived or wider-scoped
          token.
        - A write-scoped token is needed again only to run `kamal setup` or
          `kamal deploy` from a laptop, which this project does not do —
          CI pushes with the built-in `GITHUB_TOKEN`. Mint one at that
          point rather than keeping one alive.
        - Branch protection (step 3) remains optional and needs GitHub
          Team.
- [ ] Phase 6: Verify + handoff

### Phase 6 progress

**Step 1 — smoke tests (2026-08-18).** Verified live: root serves the
coming-soon page, an arbitrary path 404s, `/up` returns 200, HTTP 301s to
HTTPS, and responses carry `cf-ray` / `server: cloudflare`. Sentry
confirmed end to end — a message sent from the production container
arrived as issue PLAYEMPIRE-1. Drift audit clean (every hit was in this
scratchpad or the TARGET sections Phase 6 rewrites, plus the known
`.vscode/extensions.json` false positive).

Three defects found, all fixed but **not yet deployed**:

- **Active Storage had no database tables.** `active_storage:install` was
  never run — not by rails-base, not by any phase of this setup — so
  `active_storage_blobs` and friends did not exist in any environment. Every
  piece of R2 configuration was correct and inert: the first attachment
  would have raised `PG::UndefinedTable`. Migration
  `20260818233218_create_active_storage_tables` added and run locally.
- **Every R2 upload failed on checksums.** Current `aws-sdk-s3` computes a
  CRC32 for every request, Active Storage separately sends `Content-MD5`,
  and R2 rejects a request carrying both (`InvalidRequest: You can only
  specify one non-default checksum at a time`). S3 tolerates it, so this
  cannot be caught by testing against S3. Fixed with
  `request_checksum_calculation: when_required` and
  `response_checksum_validation: when_required` in `config/storage.yml`.
  A dev-bucket upload now round-trips.
- **Sentry reported from every environment.** `enabled_environments` was
  unset, which means all of them. Because `SENTRY_DSN` lives in `.env` and
  dotenv loads `.env` in test as well as development, a local spec run
  touching an error path shipped events to the same project the live site
  uses — one such event (from reproducing the Phase 5 lint failure) is
  issue PLAYEMPIRE-2. Now pinned to `%w[production]`.

  Both defects above share a root cause worth keeping: every check made
  until this point was a property of the *configuration* — the service
  resolves, the credentials authenticate, the bucket lists, the custom
  domain serves — and none of them touched the database or performed an
  upload. A check that cannot fail when the feature is broken is not a
  check. Same shape as the Phase 5 lesson about secret values.

**Vector was logging an error every 30 seconds.** `host_metrics` cannot
`statvfs` `/sys/kernel/debug/tracing`, so it logged a Permission denied
roughly 2,880 times a day. It does not reach BetterStack (the config has no
`internal_logs` source, so the allowance is unaffected) but it would bury a
real Vector problem. `.kamal/hooks/post-deploy` now excludes the kernel
pseudo-filesystems by type alongside the Docker mounts; applied to the VM
and confirmed silent since the restart.

- When checking whether a Vector fix worked, count from the restart
  timestamp, not `--since "N min ago"` — the latter still shows lines from
  the pre-restart process and the fix looks like it did nothing.

Remaining in Phase 6:

- [ ] Deploy, then confirm an R2 upload round-trips **in production**
      (the local check only proves the dev bucket).
- [x] **Test email through Brevo sent 2026-08-18** from the production
      container, From `no-reply@mail.playempire.org` to the user. Accepted
      by `smtp-relay.brevo.com:587`, which is itself meaningful: the SMTP
      key is IP-restricted to the VM, so acceptance proves the send came
      from 192.0.2.1. Confirmed independently through Brevo's account
      API, where the day's send allowance had dropped to 299 of 300.
      - `ActionMailer::Base.mail` is not a public class method — a smoke
        test has to go through a mailer class or build a `Mail` object and
        hand it `ActionMailer::Base.smtp_settings`.
      - Brevo's transactional event API returned nothing for the message
        within a few minutes of sending. The allowance counter is the
        quicker confirmation.
      - Still worth the user's eyes: that it lands in the inbox rather than
        spam, and that the headers show DKIM passing and DMARC aligned.
- [ ] Confirm BetterStack is showing the app's logs, and that kamal-proxy
      port-80 noise is absent.
- [ ] Configure Sentry alert rules.
- [ ] D6.1 — frontend aesthetic, then the styleguide.
- [ ] Steps 3 and 5 of the skill: fold durable decisions into CLAUDE.md
      proper, rewrite the TARGET sections in present tense, hand off, and
      delete this scratchpad.

### Notes

- MCP status at setup start: Cloudflare Developer Platform MCP connected;
  no Sentry MCP configured. Phase 6 Sentry verification will use the
  fallback path unless `.mcp.json` is filled in after Phase 2.
- **Phase 3 step 11 is already done.** The three single-database edits
  (`connects_to` in `application.rb`, dropping `database: cache` from
  `config/cache.yml`, `writing: primary` in `config/cable.yml`) were made
  during Phase 1 alongside the `CreateSolidQueueCacheAndCableTables`
  migration, so the Solid stack was coherent before it first booted. Don't
  redo them in Phase 3.
- **`/rate_limited` route does not exist yet.** `config/initializers/rack_attack.rb`
  redirects throttled requests there. Add the route and a view before launch,
  or a rate-limited visitor gets a routing error instead of the intended page.
- **`mission_control-jobs` is not mounted.** Mounting it needs a controller
  carrying admin auth, which doesn't exist yet. Defer the mount and the
  `config/initializers/mission_control_jobs.rb` settings to the
  `rails-authentication` skill. Leaving it unmounted fails closed.
- **Hosting is in Europe, against the skill's Ashburn default.** Hetzner's
  cheap CX (Intel) and CAX (ARM) lines are EU-only; Ashburn and Hillsboro
  carry AMD only. The cheapest Ashburn box is CPX11 at $20.49/mo for 2 GB,
  against CX23 at $6.49/mo for 4 GB in Nuremberg — cheaper *and* twice the
  RAM. That is not a Hetzner quirk: DigitalOcean, Linode, and Vultr all
  charge ~$24/mo for 4 GB in the US. The cost is ~90-110ms per click for a
  US player, which a world that advances every few seconds absorbs. Revisit
  if a US-concentrated player base actually shows up; moving a Kamal app
  between VMs is a `deploy.yml` edit, not a rebuild.
  - Never pair Neon Helsinki with Frankfurt, or vice versa — ~1,500km puts
    the database ~25-30ms from the app. Keep both in the Frankfurt/Nuremberg
    pairing.
  - Prefer CX (x86) over CAX (ARM): GitHub Actions runners are x86_64, and
    arm64 images would need QEMU emulation or ARM runners. The Dockerfile
    and `ci.yml` assume amd64.
- **`config/initializers/sentry.rb` diverges from rails-base on purpose.** It
  adds a `before_send` hook that nils the request body and cookies and drops
  the `Authorization` header. `send_default_pii = true` stays on, so client IP
  and user identity still reach Sentry. Without the hook, a failed sign-in
  posts the plaintext password: `RequestInterface` reads the body straight off
  Rack, and `config.filter_parameters` never applies to it — sentry-rails uses
  that filter only in its log subscribers. Anything sensitive added later needs
  scrubbing here, not in `filter_parameter_logging.rb`.
- Nineteen handoff notes for upstream `rails-base` are waiting in `working/`:
  `rails-base-solid-migration-strong-migrations.md`,
  `rails-base-rubocop-excludes-working-dir.md`,
  `rails-base-sentry-pii-scrubbing.md`,
  `rails-base-hetzner-ashburn-default.md`,
  `rails-base-r2-bucket-location-pinning.md`,
  `rails-base-verify-dns-before-cutover.md`,
  `rails-base-r2-credential-smoke-test.md`,
  `rails-base-betterstack-collector-replaces-vector.md`, and
  `rails-base-ghcr-vm-pull-credential.md`, and
  `rails-base-phase3-template-gaps.md`, and
  `rails-base-kamal-setup-exceeds-command-timeouts.md`, and
  `rails-base-dnssec-breaks-nameserver-cutover.md`,
  `rails-base-secret-handling-brief-user-upfront.md`, and
  `rails-base-cloudflare-zone-pending-blocks-proxying.md`, and
  `rails-base-cache-rule-kills-asset-caching.md`, and
  `rails-base-gh-secret-set-body-file-flag-does-not-exist.md`, and
  `rails-base-dev-r2-breaks-zeitwerk-lint-job.md`,
  `rails-base-active-storage-never-installed-and-r2-checksums.md`, and
  `rails-base-vector-tracefs-statvfs-errors.md`.

#### Accepted / deferred drift

- `config/environments/production.rb:22` — commented-out stock
  `config.asset_host = "http://assets.example.com"`. Stock Rails config
  for the Propshaft asset CDN, a different setting from the
  `active_storage.asset_host` we do set. Left as shipped.
- `config/environments/test.rb:40` — `default_url_options` host
  `example.com`. Correct for the test environment; not a placeholder.
- `config/environments/development.rb:35` — `asset_host` set to the
  `pub-69910bfb...r2.dev` URL. Correct and permanent: that is the
  **development** bucket's public URL, and only the production bucket got a
  custom domain. Not to be confused with the production `pub-45bdc6bf...`
  URL, which Phase 4 replaced with `assets.playempire.org`.

- `CLAUDE.md:158` — `ruby_llm` / `anthropic` / `openai` named in the
  "Notable Gems (TARGET)" section. Intentional: it documents that no AI
  client gem ships. Phase 6 rewrites this section anyway.
- Resend still appears in `README.md`, `docs/PROJECT_ADR.md`, and CLAUDE.md's
  own TARGET sections. Expected — the drift audit excludes those paths, and
  Phase 6 rewrites them. Fix them there, not before.
- When Phase 3 applies `references/deploy_yml_template.yml`, carry the same
  two changes made here: drop the AI variables, and use `BREVO_SMTP_LOGIN` /
  `BREVO_SMTP_KEY` in place of `RESEND_API_KEY`. The template ships the
  rails-base defaults.

## Capturing learnings: prefer skills, recognize upstream-worthy knowledge

When you discover a gotcha, fix, or non-obvious pattern worth remembering, the first instinct is **update a skill file**, not write a memory. Skills live in git, persist across sessions, and travel with the project. Memories are personal to one Claude install.

Then ask: is this knowledge project-specific, or would any Rails 8 project forked from `rails-base` benefit?

- **Project-specific** (this app's domain models, business logic, one-off ops choices) → update the relevant skill in this repo and commit.
- **Generic / stack-level** (Rails 8 behavior, gem interactions, Postgres, Kamal, Cloudflare, the testing harness, anything in the default rails-base stack) → the skill update belongs upstream in `rails-base`, not here. Do NOT edit `rails-base` directly — the user controls when and how upstream changes land. Instead, write a notes file to `working/rails-base-<topic>.md` describing exactly which skill file to change, what to add or remove, and why. Mention the file's existence to the user at the next pause point so they can hand it to a `rails-base` Claude session.

`working/` is gitignored. The notes file is a handoff, not a permanent artifact — be specific enough that the upstream Claude can act on it without re-doing the diagnosis.

If this repo IS `rails-base` (see "Rails-Base Foundation Repo" above), "upstream" is here — just update the skill directly.

## Philosophy

Boring stack. YAGNI. Mostly use Rails defaults. Minimize dependencies including gems. Server-side rendering with Hotwire over SPA complexity. Postgres for everything at launch — one datastore to run, back up, and pay for — with Redis or anything else added only when a specific limit is hit, not preemptively. Normalize first, denormalize only when profiling proves it necessary. Build a hobby-sized project quickly on free/cheap-tier services first, and assume we can scale it later if it gets popular.

## Language

Applies to what Claude writes to the user **and** to durable text in the repo — skills, docs, code comments. The reader was **not** in the work and does not share the vocabulary built up doing it. This is a hard default:

- Meaning before name. Say what a thing does in plain words first; the technical term, metric, or filename goes in parentheses if at all. "A spec that drives a real browser, so the JavaScript actually runs (`spec/system/`)" — **NOT** "the Cuprite suite".
- Plainify text. A term made up or coined while working on a task ("golden," "straggler sweep," "rigor gate," "loopback verification," "the Phase 3 spike") gets rephrased as plain English. Explain things to the user as if they have little knowledge of the docs and skills. Industry jargon — Rails, Postgres, HTTP terminology — is acceptable; jargon invented for Claude task management and skills is not. When you see made-up jargon in skills or plans, plainify it. The target is not only invented words — a real English word that is rare, archaic, or used metaphorically costs the reader the same stop-and-decode ("gloss" for *define*, "slide" for *drift*). The test is not "did I coin this?" but "will the reader have to stop and decode it?" Often the fix is deletion rather than substitution: "isn't seedable in any clean way" just loses "clean."
- Names that exist in the code are exempt. If a term is a class, method, column, or symbol in this repo (`FormSubmission`, `params.expect`, `rspec:claude`), keep it — it is what you would grep for. Define it at first use rather than renaming it in prose. The reverse mistake is worse: before coining a name, grep `app/` and `lib/` to see whether the thing already has one. Prose that renames an existing identifier destroys the only word you could have searched for.
- Don't name a thing after a virtue. No "honest," "clean," "healthy," "trust," "do-no-harm," "incumbent" as terms of art. Name what the thing measures or does. A loaded word smuggles in a judgment and makes the opposite case sound like a vice. Genuinely established terms of art are fine even when they sound loaded ("ground truth," "naive baseline," "trusted input" in the security sense, "health check" for the `/up` endpoint machinery). The rule is about *naming* — a quantity, a mode, a state, a heading. The same word doing ordinary work as a verb or as plain advice is fine: "validate, don't trust blindly" stays. The list above is a sample, not a closed set — "sane," "solid," "proper" fail the same way.
- No wordplay, puns, or cutesiness. A sentence whose point depends on noticing that a word is used two ways costs the reader a re-read and breaks the moment either term is renamed. Say it straight.
- Plainifying must not change what the sentence claims. Hedges are usually load-bearing: "Turbo Drive intercepts the click unless the link opts out" is **not** "Turbo Drive handles navigation." Before simplifying a factual statement, find where it was established and check the simpler version is still true there. Check the new word also attaches to the right noun: the broadcast isn't slow, the connection it arrives over is.

## Stack (TARGET — aspirational until rails-setup is complete)

> The Stack / Notable Gems / Third-Party Services blocks below describe what a **launched** project forked from rails-base looks like. On a freshly forked repo, most of this isn't wired up yet — that's what `rails-setup` does. **The final step of `rails-setup` rewrites these sections in present tense** to reflect what's actually configured (and what's been opted out). Until then, treat them as the destination, not the current state.

- Ruby 4.0.5 / Rails 8.1.3 / PostgreSQL possibly with pgvector / Kamal 2 to Hetzner Cloud (Ashburn)
- Production database: Neon (us-east-1); a continuously-running site needs a paid plan, see `docs/PROJECT_ADR.md`. Development: Docker probably `pgvector/pgvector:pg18`
- SCSS via dartsass-rails (not the default cssbundling or Tailwind)
- RSpec + FactoryBot for testing (use explicit `FactoryBot.build`/`FactoryBot.create`, no shorthand)
- RuboCop with `rubocop-rails-omakase`; Brakeman for security; Bullet for N+1 detection in dev
- Solid Queue, Solid Cache, Solid Cable installed via `bin/rails *:install` in Phase 1, backed by the primary Postgres DB
- Pagy 43+ for pagination (`Pagy::Method` in controllers, `Pagy::NumericHelpers` in helpers — NOT the old `Pagy::Backend`/`Pagy::Frontend`)

## Notable Gems (TARGET)

These are the less-common gems in the Gemfile that Claude may not assume are present:

- *(no AI client gem)* — the Gemfile deliberately ships none. `ruby_llm` for several providers, `anthropic` or `openai` for one; see the `rails-stack` skill's `references/gem-shortlist.md` § AI and LLM clients
- **flipper** / **flipper-active_record** / **flipper-ui** — feature flags
- **mission_control-jobs** — web UI for inspecting and retrying Solid Queue jobs, mounted at `/jobs` behind auth
- **ahoy_matey** — analytics/visit tracking
- **pagy** — pagination
- **rails-pg-extras** — Postgres diagnostics (`rails pg_extras:diagnose`)
- **refrigerator** — freeze app in production to detect code loading issues
- **rotp** — TOTP-based 2FA
- **resend** — transactional email delivery (dev: letter_opener)
- **rails_semantic_logger** — structured logging, ships to Better Stack in production
- **strong_migrations** — catches unsafe migrations
- **database_consistency** — audits schema vs. model agreement (uniqueness validations with no unique index, `presence` on nullable columns, mismatched foreign key types). Runs in CI as the `schema_consistency` job; configured in `.database_consistency.yml`

## Third-Party Services (TARGET — may be partially or fully opted out per D2.1)

- **Sentry** — error tracking. `Sentry.capture_exception(e)` / `Sentry.capture_message(msg)`. Config: `config/initializers/sentry.rb`
- **Better Stack** — log aggregation via `rails_semantic_logger`. Production only; dev logs to stdout
- **Resend** — transactional email. Dev uses letter_opener. Production: `config.action_mailer.delivery_method = :resend`
- **Cloudflare R2** — S3-compatible file storage (Active Storage). For uploading static assets, see the `r2-upload` skill.
- **Cloudflare AI Gateway** — all LLM calls are proxied through it, whichever provider and client the project picks. For choosing a client, gateway setup, RAG, embeddings, and pgvector usage, see the `ai-features` skill.
- **Flipper** — feature flags: `Flipper.enable(:feature)` / `Flipper.enabled?(:feature, current_user)`

## Rails 8 controller idioms

- **`params.expect`**, not `params.require(...).permit(...)`. Rails 8 idiom. The bracketed syntax (`params.expect(widget: [:name, :description])`) is what new controllers should use.
- **Array of hashes** in params is expressed with a double bracket: `params.expect(widgets: [[:name, :description]])` permits `params[:widgets]` as `[{name:, description:}, ...]`. Without the inner brackets, Rails treats it as a single hash.
- **Form re-render status**: `render :new, status: :unprocessable_content` (Rails 8). `:unprocessable_entity` is deprecated.
- **Successful destructive action** (delete/archive): `redirect_to ..., status: :see_other` is preferred (303). Rails 8's 302 default mostly works with Turbo, but 303 removes a class of subtle navigation bugs and is what Turbo documents.
- **Bad input** (param count out of range, malformed body, etc.): `head :bad_request and return`.
- **Empty response** for Turbo-only / API endpoints with no body: `head :no_content`.

## Transaction safety for side effects

A database transaction is not a logical transaction — anything outside Postgres (jobs, email, HTTP calls to Anthropic/Resend) is not protected by a rollback.

- **Jobs and mailers are already handled.** `config/initializers/active_job.rb` sets `ActiveJob::Base.enqueue_after_transaction_commit = true`, so `perform_later` and `deliver_later` defer until the transaction commits and are dropped if it rolls back. Note this is *not* Rails' default — 8.1 defaults it to `false`, and the old `config.active_job.enqueue_after_transaction_commit` setting was removed in 8.1, so setting it there is a silent no-op.
- **Everything else** — third-party API calls, cache invalidation, webhooks — goes in `ActiveRecord.after_all_transactions_commit { ... }` (Rails 8, no gem needed). It runs the block immediately when there is no open transaction, so it is safe to call unconditionally.
- Prefer both of the above over `after_commit` model callbacks when the side effect belongs to a use case rather than to the record's lifecycle.

## Agent teams

If experimental agent teams are enabled in this session (see your global settings), proactively suggest spinning one up when work is genuinely parallelizable across model/controller/view/spec layers. Don't wait to be asked. For the role split, skill loading per role, dispatch lifecycle, and behavioral patterns to watch for, load the `agent-team` skill before spawning.

## Git Commits

Only commit when explicitly asked. When a chunk of work is done and the user moves on to something else, stop and ask before making further commits. Don't `git push` or trigger deploys — the user does that.

## Deploying

Deploys happen via GitHub Actions on push to `main`. For the full deploy + post-deploy verification workflow (Sentry, BetterStack, smoke tests, rollback, Kamal admin commands like `kamal app logs` / `kamal app exec`), see the `deploy-and-verify` skill.

## Production Env Vars

Production env vars (Rails master key, DB URL, Sentry/Resend/R2/Anthropic credentials, etc.) are set as GitHub Actions secrets. For the authoritative list and how to provision each service, see the `rails-setup` skill.

## When to Add New Gems

Before adding a gem: Is this in Rails core already? Can I write 50 lines instead? Is it actively maintained, minimal in dependencies, and widely downloaded?

Red flags: no updates in a year, many unanswered issues, under 10K downloads/day, incompatible with Rails 8, or requires architecture changes.

Good candidates: complex domains (payments, image processing), well-maintained, popular, minimal deps.

When the answer is "yes, we need one," load the `rails-stack` skill — `references/gem-shortlist.md` lists vetted candidates by problem, starting with the cases Rails 8 already handles without a gem.

## Gotchas — where to look

Each cluster of gotchas has a home in a skill (which loads on demand
when the relevant work is happening), rather than living here.

| When you're doing... | Load |
|---|---|
| Anything in `config/`, the Dockerfile, or Kamal/deploy infra | `rails-stack` skill § `configuration.md` |
| Adding, choosing, or configuring a gem; local dev broken (Postgres, dartsass, `bin/dev`) | `rails-stack` skill |
| Writing or fixing a migration | `strong-migrations-pg18` skill |
| Anything Turbo / Hotwire / Stimulus / system specs | `rails-turbo` skill |
| Running or debugging specs | `rails-testing` skill |
| Anything Cloudflare AI Gateway / Anthropic / pgvector / RAG | `ai-features` skill |
| Keying a hash, grouping rows, reconciling data from another system, or a script that writes a file other code reads | `ruby-lookups-and-grouping` skill |
| R2 uploads | `r2-upload` skill |
| Auth (signup / signin / password reset / rack-attack) | `rails-authentication` skill |
| Deploys / Sentry / BetterStack post-deploy verification | `deploy-and-verify` skill |

The few items that don't fit any of the above:

- Dev DB connects via TCP (`host: localhost`), not Unix socket — Docker Postgres has no socket at `/tmp`.
- `.env` file required: `cp .env.example .env` (gitignored; see `.env.example` for vars).
- `.mcp.json` is project-scoped and gitignored. Copy `.mcp.json.example` if MCP servers aren't configured.

### Supervising a backgrounded `rails runner` job

`bin/rails runner path/to/script.rb` replaces its own command line with the **absolute path of the script and nothing else** — the words `ruby`, `bin/rails` and `runner` are gone. So checks like `pgrep -f ruby` report a running job as absent.

Capture the PID at launch and ask the kernel instead:

```bash
bin/rails runner foo.rb > foo.log 2>&1 &
echo $! > foo.pid

kill -0 "$(cat foo.pid)" && echo alive   # exit 0 means the process exists
ls -l foo.log                            # or: is the output still growing?
```

If all you have is a name, `pgrep -f <script-basename>` should match — but a zero result there means "didn't find it," not "it's gone."

### Database reset

```bash
rails db:reset                                    # development: drop + create + migrate + seed
rails db:reset RAILS_ENV=test                     # test
rails db:drop db:create db:migrate RAILS_ENV=test # skip seeds
```

If `db:drop` fails with "database is being accessed by other users," `pkill -f "bin/dev"` first.
