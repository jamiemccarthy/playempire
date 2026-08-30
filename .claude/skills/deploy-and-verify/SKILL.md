---
name: deploy-and-verify
description: >
  Deploy this Rails app to production (push to main → GHA → Kamal) and verify it's healthy
  via Sentry, BetterStack, and a smoke test of the production URL. Load when shipping,
  checking a deploy, or monitoring for post-deploy errors.
---

> Several values below — production hostname, Sentry org/project slugs, BetterStack source
> IDs, the launch-gate Flipper flag name — are rewritten from placeholders during
> `rails-setup` Phase 6. Until then, treat `<your-domain>`, `<your-sentry-org>`, `<your-app>`,
> `sXXXXXX`, and `<launch_gate_flag>` as fill-in slots.

# Deploy and Verify

## Deploying

Deployment is triggered by pushing to `main`. GitHub Actions runs the CI pipeline, then Kamal deploys to the Hetzner server.

```bash
git push origin main
```

Watch the deploy: go to the repository's Actions tab on GitHub to monitor progress. Kamal runs `docker-entrypoint` which runs pending migrations before the new container goes live.

## Post-Deploy Verification

### 1. Smoke-test the site

Open `https://<your-domain>/` and confirm:
- The page loads (no 500, no blank screen)
- If the launch-gate Flipper flag is disabled: coming soon page appears
- If enabled: homepage renders correctly

### 2. Check Sentry for new errors

Use the Sentry MCP to look for errors introduced by this deploy:

```
mcp__sentry__search_issues
  organization_slug: <your-sentry-org>
  project_slug: <your-app>
  query: is:unresolved
```

Look for issues with a "First seen" timestamp near the deploy time. Any new `ActionView`, `ActiveRecord`, or `NoMethodError` exceptions warrant investigation before declaring the deploy healthy.

### 3. Check BetterStack logs

Review the BetterStack log tail for the minutes immediately following deploy. Look for repeated 5xx errors, unexpected exceptions, or slow queries (Bullet N+1 warnings don't appear in production, but ActiveRecord slow query logs do).

If the project uses WebSockets, note that a deploy is exactly when Action Cable
delivery can break silently — a bad `cable.yml` value kills the listener thread
at boot, and the site otherwise looks fine. If `rails-turbo`'s
`references/cable-monitoring.md` is wired up, confirm `cable.delivery` lines
are still arriving; that check is worth an alert rather than a manual look.

### 4. Verify OTel traces are flowing

After the first few requests post-deploy, check that Rails traces are arriving in BetterStack (the Rails OTel source dashboard for this project).

If spans are absent after a few minutes of traffic, check whether the token reached the container — its length, not its value:
```bash
kamal app exec --reuse -- sh -c 'printenv BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN | wc -c'
```
`0` means missing or empty; anything larger is the length of the value plus one. If it's empty or missing, the SDK silently skips all configuration — see Gotchas below.

Don't run `printenv | grep <NAME>` — that prints the live value into the terminal and therefore into the session transcript, and the only remedy afterwards is rotating the secret. The `sh -c` wrapper is required either way: `docker exec` doesn't invoke a shell, so an unwrapped pipe isn't a pipe (see Gotchas).

If a separate Cloudflare AI Gateway OTel source is configured, note that it's wired entirely in the CF dashboard and does not depend on the Rails deploy.

### 5. Verify assets loaded correctly

Open the browser DevTools Network tab on `https://<your-domain>/` and confirm:
- `application.css` loads with a digest fingerprint (e.g. `application-abc123.css`)
- No 404s for JS or CSS assets
- Any R2-hosted assets load from `assets.<your-domain>` (confirms R2 + CORS working)

## Useful Kamal commands (from laptop)

These all read `.kamal/secrets` for the ghcr.io PAT + SSH key — they
work from a freshly cloned repo as long as that file is populated. It wins
over the committed `.kamal/secrets-common`, so nothing has to be exported
into the shell first.

```bash
kamal app logs                      # tail recent logs
kamal app logs -f                   # follow / live tail
kamal app details                   # which image is running, restart counts, uptime
kamal app containers                # list every container Kamal manages on the VM
kamal console                       # production rails console (alias, see below)
kamal shell                         # bash in the running container (alias)
kamal dbconsole                     # psql against the production database (alias)
kamal app exec --reuse 'bin/rails db:migrate'  # one-off command (non-interactive)
kamal app restart                   # restart the app container without redeploying
kamal lock status                   # check whether a deploy is in progress / stuck
kamal lock release                  # release a stuck lock (only when you know it's stale)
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

If you need to add a `runner` shortcut, don't do it as an alias. Kamal
joins an alias to its arguments with a plain space, so
`kamal runner 'puts 1'` expands to `bin/rails runner puts 1` and exits 0
having run `puts` with no arguments. Aliases only work for commands that
take no further arguments.

For `kamal app exec` commands that need inline env var overrides, see
the `sh -c` gotcha below.

## Rollback

If the deploy is broken, Kamal can roll back to the previous container:

```bash
kamal rollback
```

This restarts the previously-running Docker image without running migrations. If the bad deploy ran a migration, you may need to roll that back separately with `rails db:rollback` via `kamal app exec`.

## Gotchas

### Migrations

- Migrations run automatically in `docker-entrypoint` via `db:prepare`, using `DATABASE_URL_NEON_UNPOOLED` (the direct, non-pooled Neon connection). This is intentional: Neon's default `DATABASE_URL` goes through PgBouncer in transaction mode, which doesn't guarantee session continuity — Postgres advisory locks are session-scoped, so `pg_advisory_unlock` can fail on a different backend connection, causing `ActiveRecord::ConcurrentMigrationError: Failed to release advisory lock`. The unpooled URL bypasses PgBouncer entirely. If you see this error in Sentry, check that `DATABASE_URL_NEON_UNPOOLED` is set in the container (see below).
- Make sure pending migrations are safe to run under traffic — strong_migrations will catch unsafe ones at deploy time.

### Adding a new prod env var or secret

A new prod env var must be wired through in **five places**, or it will silently be empty in the running container (and you'll diagnose it the hard way, perhaps via a `ConfigurationError` in `SolidQueue::FailedExecution`, OTel SDK skipping configuration, migrations falling back to the polled URL, etc.):

1. **GitHub Actions secrets UI** — for anything the deploy job consumes, use the **`production` environment**: https://github.com/<user>/<project-name>/settings/environments → `production` → Add secret (or Add variable for a non-secret). Not the repository page at `/settings/secrets/actions` — secrets there are readable by every job on every pushed branch, including pull-request jobs, and the deploy job is the only one that should see production credentials. Reach for the repository page only for a secret CI itself needs, which with per-environment test credentials should be none. See the `rails-stack` skill's `references/configuration.md` § Secrets.
2. **`.github/workflows/ci.yml`** — the deploy job's `env:` block (`FOO: ${{ secrets.FOO }}`), and the guard loop below it if the var is one the app cannot run without.
3. **`.kamal/secrets-common`** — a `FOO=$FOO` line, for a secret. This file is committed and holds no values; it is what tells Kamal to read `FOO` from the deploy job's environment. Omit the line and the deploy stops with `Secret 'FOO' not found` before anything ships. Skip this one for an `env: clear:` var, which is a literal in `config/deploy.yml` and never looked up in a secrets file.
4. **`config/deploy.yml`** — add it to the `env: secret:` (or `env: clear:` for non-secrets) list, so Kamal copies it into the container.
5. **`.env.example`** — add a blank line so devs know it's expected locally too.

Skipping step 3 stops the deploy. Skipping any of the others produces a silent empty-string in prod.

To verify any secret is actually present in the running container, ask for its length rather than its value:
```bash
kamal app exec --reuse -- sh -c 'printenv <VAR_NAME> | wc -c'
```
`0` means missing or empty. Never `printenv | grep <VAR_NAME>` — that puts the live secret in the transcript, and rotation is then the only remedy.

`--reuse` runs inside the container already serving traffic; without it Kamal starts a new one and leaves the laptop's registry token on the host (see § Useful Kamal commands).

### OTel spans not appearing

1. Check the env var as above — if `BETTERSTACK_OTEL_RAILS_SOURCE_TOKEN` is empty, no spans will ever be sent.
2. If the token is set but spans are still absent, check the BetterStack log source for OTel-related ERROR lines from the exporter thread.
3. No collector is needed — the app sends OTLP directly to BetterStack's ingestion endpoint.

### Identifying which registry credential the VM is holding

`/root/.docker/config.json` stores the token base64-encoded, so any
ordinary way of looking at it puts a live credential in the transcript.
Compare hashes instead — enough to tell two known tokens apart, useless
to anyone reading the output:

```bash
# on the host
ssh root@<VM> 'python3 -c "
import json,base64,hashlib
c=json.load(open(\"/root/.docker/config.json\"))
tok=base64.b64decode(c[\"auths\"][\"ghcr.io\"][\"auth\"]).decode().split(\":\",1)[1]
print(hashlib.sha256(tok.encode()).hexdigest()[:16])"'

# locally, against a candidate held in a shell variable
printf '%s' "$TOKEN" | shasum -a 256 | cut -c1-16
```

A `KeyError` on `ghcr.io` means the host holds no registry credential.
That is the intended resting state, not a gap: nothing on the host pulls
between deploys, and ghcr.io accepts only classic PATs, whose scopes cover
the whole GitHub account rather than one repository. Sequence matters when checking: `kamal deploy` and the
non-`--reuse` `kamal app exec` forms rewrite this file, so run the check
**before** any Kamal command, or you'll be measuring the token that
command just installed rather than the one that was there.

### CF AI Gateway OTel secret

`BETTERSTACK_OTEL_CFAIG_SOURCE_TOKEN` is configured as a secret in the Cloudflare AI Gateway dashboard (Settings → Secrets) — it never goes through Kamal or the Rails container. Do not add it to `deploy.yml` secrets or the CI workflow.

### `kamal app exec` and inline env vars: wrap in `sh -c`

`kamal app exec --reuse 'CMD'` ultimately runs `docker exec CONTAINER <argv>`, where `<argv>` is the command after Shellwords-style splitting. `docker exec` does **not** invoke a shell, so a leading `VAR=value` token is not parsed as an env assignment — it's treated as the executable name, and you get:

```
OCI runtime exec failed: exec: "DATABASE_URL=": executable file not found in $PATH
```

This breaks any hook that tries to override an env var inline, e.g. running migrations against an unpooled connection:

```sh
# Broken — DATABASE_URL= is interpreted as the program to exec
kamal app exec --reuse 'DATABASE_URL="${VAR:-$DATABASE_URL}" bin/rails db:migrate'
```

Wrap the command in `sh -c` so a shell inside the container does the assignment and variable expansion:

```sh
kamal app exec --reuse 'sh -c '\''DATABASE_URL="${VAR:-$DATABASE_URL}" bin/rails db:migrate'\'''
```

The expansion of `$VAR` happens inside the container, where the env var is defined — not on the deploy host. The same pattern applies to pre-deploy and post-deploy hooks in `.kamal/hooks/`.

### Sentry alert grouping: static message, variable detail in `extra`

Sentry groups issues by the **message string**. For a recurring or parametrized alert (a periodic health check, a per-record warning), interpolating the variable detail into the message makes **every distinct value a separate Sentry issue** — a spreading problem fragments into dozens of alerts. Use a **static** message and put the variable detail in `extra:`:

```ruby
# BAD — each feed/age becomes its own issue
Sentry.capture_message("Source-data stale: feed=ed_visits age=25d", level: :error)

# GOOD — one grouped issue; the variable detail rides in extra
Sentry.capture_message("Source-data stale",
  level: :error, extra: { stale: stale, threshold_days: 15 })
```

Specs for these alerts should assert on `extra`, not a message regex — see the `rails-testing` skill's rspec-patterns reference.

### Solid Queue recurring jobs: cron strings, and computing the next run

`config/recurring.yml` `schedule:` accepts both natural-language (`every 15 minutes`) and a **raw cron string** via Fugit (`"7,22,37,52 * * * *"`). Use a cron string to **stagger** a new recurring job off the :00/:15/:30/:45 minutes that every-15-min jobs all land on, avoiding contention.

**Recurring jobs aren't pre-scheduled.** If a job is enqueued on the fly by a recurring *dispatcher* (a recurring task that calls `SomeJob.perform_later` when it fires), there is **no row in `solid_queue_scheduled_executions`** ahead of time — it materializes at dispatch and runs almost immediately. What Solid Queue holds is the recurring *schedule* (`solid_queue_recurring_tasks`, loaded from `recurring.yml`). To compute when a dispatcher next fires:

- `SolidQueue::RecurringTask#next_time` returns only the **immediate** next tick and takes no argument — you can't iterate future ticks with it.
- To walk ticks, parse the cron with **Fugit** (already loaded by solid_queue) and iterate, in **UTC** so it matches how the supervisor evaluates the schedule on a UTC prod server (and is deterministic in tests):

```ruby
task   = SolidQueue::RecurringTask.find_by(key: "my_dispatcher")
cron   = Fugit.parse(task.schedule)              # Fugit::Cron
cursor = Time.current.utc
tick   = cron.next_time(cursor).to_t.utc         # next occurrence strictly after cursor
# advance cursor = tick + 1 for the one after
```

When the dispatcher has its own gate (e.g. "only fan out Wed–Fri 12–19 UTC + a daily baseline"), the raw next tick is usually a no-op — expose the gate as a class predicate (`self.enqueues_at?(now)`) and iterate ticks until one passes it; that's the *meaningful* next run. Bound the loop (a daily baseline guarantees a hit within ~24 h). Testing: create the row directly (only `key` + `schedule` are `NOT NULL`) and `travel_to` a UTC time.

### `retry_on` + `perform_now` swallows the exception (console / rake)

A job with `retry_on SomeError, wait:, attempts:` run via `perform_now` (a console loop, a rake task) does **not** raise on failure. `retry_on` installs a `rescue_from` that catches the error and calls `retry_job` → which `perform_later`s a retry — so `perform_now` returns "cleanly" and the error is swallowed into the queue (a worker must actually retry it). A console `SOURCES.each { Job.perform_now(s) }` loop won't blow up on a bad source; it silently enqueues a retry and moves on — check logs / the job's provenance rows, don't trust the loop to have surfaced the failure. (For the spec-side implications, see the `rails-testing` skill's rspec-patterns reference.)

### VM out-of-memory: silent SIGKILL, no Sentry/BetterStack trace

Symptom: a `kamal app exec` task (or in-Puma job) dies with **nothing in Sentry/BetterStack** — the SSH session just closes and nothing was written. With no swap, the kernel OOM-killer fires instantly and SIGKILLs the process; SIGKILL leaves no Ruby trace, hence the silent death.

Two surprises:

- **Kamal containers are uncapped by default.** `docker inspect <container> | grep -iA1 '"Memory"'` shows `"Memory": 0` = no cgroup limit, so the container can use *all* host RAM. "Raise the container's memory limit" is a non-lever (already unlimited); the levers are host RAM and swap.
- **The default Hetzner box is small with no swap** (e.g. 2 GB / 0 swap), so a full RAM has no cushion and OOM is immediate.

Diagnostic recipe (host shell):
```bash
sudo dmesg -T | grep -iE 'out of memory|killed process|oom-kill'        # names the killed proc + its peak RSS
free -h                                                                 # total RAM + swap
docker inspect $(docker ps -q -f label=role=web) | grep -iA1 '"Memory"' # cgroup cap? (0 = none)
```
The dmesg line gives the exact peak, e.g. `Killed process … (ruby) … anon-rss:1138108kB` (~1.1 GB); `global_oom` / `constraint=CONSTRAINT_NONE` confirms it was host RAM, not a cgroup limit.

Fixes, in order:
1. Reduce the task's peak memory (see below).
2. Add swap as a cushion — cheap, reversible, fine for a one-time heavy job:
   `fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile` (+ `echo '/swapfile none swap sw 0 0' >> /etc/fstab` to persist).
3. Temporarily resize the VM to a bigger plan for the one-time job, then scale back down (RAM/CPU resizes are reversible as long as the disk wasn't grown).

Note: with Solid Queue running **in Puma** (`SOLID_QUEUE_IN_PUMA`), moving heavy work to a background job gives **no** memory isolation — same process/container. Reduce memory or add RAM/swap.

### Memory-bounded bulk imports / rake tasks

For a rake task or job that parses a large blob and bulk-inserts on a small VM:

- **One `JSON.parse` of a big file is the memory floor** — it materializes the whole array. Holding raw + a translated copy + a merged-for-`insert_all` copy is ~3× the dataset and OOMs a 2 GB box. **Stream translate→insert in slices** (`each_slice(5_000)`) so peak is the raw array plus one slice, not 3× the whole thing. (Bounding below the raw array needs a streaming parser like `oj`/`yajl` — rarely worth a gem for a one-time load; swap/resize is simpler.)
- **Log RSS at each stage** so a long run isn't silent and the peak is visible (Linux-only; nil on macOS dev):
  ```ruby
  def rss_mb
    File.read("/proc/#{Process.pid}/status")[/VmRSS:\s+(\d+)/, 1].to_i / 1024
  rescue StandardError
    nil
  end
  ```
- **Document the RAM requirement** in the task's header comment (e.g. "parses the full feed into memory; peaks ~1.5 GB; needs >2 GB free — the 2 GB prod VM needs a temporary resize or swap").

### Other

- The Hetzner firewall allows all connections on ports 22, 80 and 443 as of 2026-04-28. If that's locked down later, it could cause problems for deploy SSH from the GitHub runner.
- dartsass compiles CSS at image build time — if assets look wrong in production, check the Dockerfile `dartsass:build` step output in the Actions log.
