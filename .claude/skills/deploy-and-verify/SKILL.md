---
name: deploy-and-verify
description: >
  Ship to production (push to main → GitHub Actions → Kamal), verify via Sentry, BetterStack,
  and a smoke test, roll back, open a production console or run one-off commands. Also for anything that
  works locally but not in production: an empty env var, `kamal app exec` errors, migration
  lock errors, out-of-memory kills, one Sentry alert splitting into many issues.
  Also for reading production logs in BetterStack: finding a request, or following one
  player's commands, clicks and pane reads to diagnose a play-page bug.
  Also for moving a live app to a new domain name.
---

# Deploy and Verify

## Deploying

Deployment is triggered by pushing to `main`. GitHub Actions runs the CI pipeline, then Kamal deploys to the Hetzner server.

```bash
git push origin main
```

Watch the deploy: go to the repository's Actions tab on GitHub to monitor progress. Kamal runs `docker-entrypoint` which runs pending migrations before the new container goes live.

To watch from the terminal, find the run by the **full** commit SHA, and poll until it exists:

```bash
sha=$(git rev-parse HEAD)
for i in $(seq 1 30); do
  id=$(gh run list --commit "$sha" --workflow ci.yml --event push --limit 1 --json databaseId --jq '.[0].databaseId // empty')
  [ -n "$id" ] && break
  sleep 5
done
gh run watch "$id" --exit-status
```

Each filter is there for a reason (checked with gh 2.101.0, 2026-10-27):

- `--commit` with a short SHA returns nothing, even for a commit whose runs have finished.
- For several seconds after `git push`, the run doesn't exist yet. `gh run list --limit 1` with no commit filter returns the *previous* push's run, which has already finished, so watching it "succeeds" at once and says nothing about this push.
- A scheduled Dependency Audit run attaches to whatever commit is at the head of `main`, so one commit can have more than one run. `--workflow ci.yml --event push` picks the deploy pipeline.

## What this project actually runs

`config/deploy.yml` is what the running app receives, under `env: clear:` and
`env: secret:` — read that file wherever it and this page disagree. The two
services the verification steps below lean on are both in use here:

- **Sentry** — the `sentry-rails` gem is in the Gemfile and
  `config/initializers/sentry.rb` reports from production only.
- **BetterStack** — logs only, no traces. The app holds no token for it; logs
  leave the VM through a Vector service, so the check is
  `ssh root@"$(cat .kamal/host)" systemctl is-active vector`.

## Post-Deploy Verification

### 1. Smoke-test the site

Open `https://playempire.net/` and confirm:
- The page loads (no 500, no blank screen)
- The homepage renders, matching the launch gate's current state (CLAUDE.md § Launch gate): with `:f202608_launched` off, the coming-soon page, and every other path 404s for anyone but a signed-in admin; with it on, the real homepage.

### 2. Check Sentry for new errors

Use the Sentry MCP to look for errors introduced by this deploy:

```
mcp__sentry__search_issues
  organization_slug: mccarthy-consulting
  project_slug: playempire
  query: is:unresolved
```

Look for issues with a "First seen" timestamp near the deploy time. Any new `ActionView`, `ActiveRecord`, or `NoMethodError` exceptions warrant investigation before declaring the deploy healthy.

### 3. Check BetterStack logs

Review the BetterStack log tail for the minutes immediately following deploy. `references/reading-production-logs.md` has the source id and queries that work. Look for repeated 5xx errors, unexpected exceptions, or slow queries (Bullet N+1 warnings don't appear in production, but ActiveRecord slow query logs do).

If the project uses WebSockets, note that a deploy is exactly when Action Cable
delivery can break silently — a bad `cable.yml` value kills the listener thread
at boot, and the site otherwise looks fine. If `rails-turbo`'s
`references/cable-monitoring.md` is wired up, confirm `cable.delivery` lines
are still arriving; that check is worth an alert rather than a manual look.

### 4. Confirm logs are still arriving

This project sends **logs only** — no OpenTelemetry. `rails_semantic_logger`
writes structured JSON to stdout, Vector on the VM collects the container logs
and ships them to BetterStack. There are no traces or spans to look for, and
nothing in `config/deploy.yml` carries an OTel token. The reason is capacity:
the free tier is 1 GB/month and this app polls continuously even at zero
traffic, so traces would exhaust it in days.

So the check is that the shipper is alive:

```bash
ssh root@"$(cat .kamal/host)" systemctl is-active vector
```

`.kamal/hooks/post-deploy` re-patches Vector's config on every deploy, so a
change made by hand on the host is gone after the next one.

### 5. Verify assets loaded correctly

Open the browser DevTools Network tab on `https://playempire.net/` and confirm:
- `application.css` loads with a digest fingerprint (e.g. `application-abc123.css`)
- No 404s for JS or CSS assets
- Any R2-hosted assets load from `assets.playempire.net` (confirms R2 + CORS working)

### 6. After a DNS or firewall change — not every deploy

The origin firewall is what makes the app's unconditional trust of
`CF-Connecting-IP` safe, and it does not change when you deploy. Re-check it
when something that *could* have moved it did: a DNS record flipped to
grey-cloud, a firewall rule loosened while debugging, a second origin added, or
Cloudflare dropped entirely.

```bash
dotenv bin/check-origin-firewall
```

The `dotenv` prefix hands the script `HCLOUD_TOKEN`, which it reads from the
process environment rather than from the file. It is not optional: without the
token the script cannot read the firewall rules, and it exits 2 rather than
reporting a pass it did not earn.

Exit 0 means every check ran and the origin is reachable only through
Cloudflare. Exit 1 means it is directly reachable and every rate limit keyed on
`request.remote_ip` is bypassable by setting a header. Exit 2 means the check
could not tell, which is not a pass — a missing or rejected token, an
unreachable VM, or Cloudflare's published ranges being unavailable.

### 7. After a change to game containers — not every deploy

After a deploy that changes `ContainerManager`, `game_containers/`, the pinned
game images, the games network or `.kamal/hooks/pre-app-boot`, check every
running game container on the host (D-20):

```bash
bin/check-game-containers
```

Exit 0 means each one is unprivileged, has no shell, and reaches only the
gateway and other games. Exit 1 names a failed check. Exit 2 means it couldn't
check, which includes there being no running game, and is not a pass.

## Useful Kamal commands (from laptop)

These all read `.kamal/secrets` for the ghcr.io PAT + SSH key — they
work from a freshly cloned repo as long as that file is populated. It wins
over the committed `.kamal/secrets-common`, so nothing has to be exported
into the shell first.

**There is one Kamal version, and `Gemfile.lock` names it.** Both the laptop
and the deploy job run the bundled binary, so `bundle exec kamal version`
answers "which Kamal deploys this app" for both. Every `kamal` command on this
page is written `bundle exec kamal` for the same reason — a `kamal` on `PATH`
is a different, separately-updated gem, and checking a Kamal behaviour against
it tells you nothing reliable about what production actually ran.

```bash
bundle exec kamal app logs                      # tail recent logs
bundle exec kamal app logs -f                   # follow / live tail
bundle exec kamal app details                   # which image is running, restart counts, uptime
bundle exec kamal app containers                # list every container Kamal manages on the VM
bundle exec kamal console                       # production rails console (alias, see below)
bundle exec kamal shell                         # bash in the running container (alias)
bundle exec kamal dbconsole                     # psql against the production database (alias)
bundle exec kamal app exec --reuse 'bin/rails db:migrate'  # one-off command (non-interactive)
bundle exec kamal app restart                   # restart the app container without redeploying
bundle exec kamal lock status                   # check whether a deploy is in progress / stuck
bundle exec kamal lock release                  # release a stuck lock (only when you know it's stale)
```

`console`, `shell`, and `dbconsole` are project aliases defined in
`config/deploy.yml`, not built-in Kamal commands. Each expands to
`app exec -i --reuse "..."`, running inside the container already
serving traffic.

Prefer `--reuse` for one-off commands generally. It's faster, and the
`kamal app exec` branches that start a *new* container also run
`docker login` on the VM first, overwriting `/root/.docker/config.json`
with the laptop's registry token — an account-wide classic PAT that
Phase 5 of `rails-setup` deliberately cleared off the host. `--reuse`
skips that login. `kamal app logs` never logs in; `kamal deploy` always
does, but leaves CI's short-lived `GITHUB_TOKEN` when CI is deploying.

### Check which project you are pointed at

Kamal reads `config/deploy.yml` from the current working directory, and nothing
in the command names the app. Every command above, run from a different
project's checkout, targets **that** project's production server. The harmless
version of the mistake is a `Net::SSH::ConnectionTimeout` against a host you
have no key for; `kamal app exec 'bin/rails db:migrate'` reaching a live
unrelated app is not harmless.

Kamal does say where it went, after the fact: every line it logs from the
server ends in `on <ip>`, and each block of output is headed `App Host: <ip>`.
Read that rather than assuming.

With several checkouts on one machine, name the config instead of relying on
the working directory:

```bash
bundle exec kamal app details -c ../otherproject/config/deploy.yml
```

`-c` is a global flag (`--config-file`, default `config/deploy.yml`), so it
works on every `kamal` command, and from any directory — including one whose
own `config/deploy.yml` is a placeholder.

## Rollback

If the deploy is broken, Kamal can roll back to the previous container:

```bash
bundle exec kamal rollback
```

This restarts the previously-running Docker image without running migrations. If the bad deploy ran a migration, you may need to roll that back separately with `rails db:rollback` via `kamal app exec`.

## When something is wrong — where to look

Load only the file that matches the problem.

| Symptom or task | Read |
|---|---|
| Adding a new production env var or secret; a value that's empty in the container; which key the container holds, without printing it; `Net::SMTPAuthenticationError` / `535` on mail sends; which registry credential the VM holds | `references/secrets-in-production.md` |
| `kamal app exec` with an inline `VAR=value`, the `-e` flag, or a new Kamal alias | `references/kamal-exec.md` |
| Moving the live app to a new domain name: DNSSEC timing, the new Cloudflare zone, mail, R2, reCAPTCHA, the old domain's redirect, a one-commit cutover | `references/changing-domain.md` |
| `ConcurrentMigrationError` during deploy; a task that dies with nothing in Sentry or BetterStack (out of memory); a bulk import on the small VM; firewall ports; CSS wrong in production | `references/troubleshooting.md` |
| The log service's monthly allowance running out; what fills the production log; measuring log volume on the VM | `references/log-volume.md` |
| Querying production logs; following what one player typed, sent and saw, request by request; which log line carries the request params | `references/reading-production-logs.md` |
| Sentry making a new issue for every value of an alert; Solid Queue recurring schedules, computing the next run, and weekly or daily slots across a clock change; `retry_on` hiding failures under `perform_now`; jobs not running or `/up/jobs` failing | `references/jobs-and-alerts.md` |
