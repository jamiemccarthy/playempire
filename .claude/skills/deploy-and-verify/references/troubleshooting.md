# Production troubleshooting

Symptoms seen after a deploy or during a heavy one-off task, and where each
comes from.

## Migrations

- Migrations run automatically in `docker-entrypoint` via `db:prepare`, using `DATABASE_URL_NEON_UNPOOLED` (the direct, non-pooled Neon connection). This is intentional: Neon's default `DATABASE_URL` goes through PgBouncer in transaction mode, which doesn't guarantee session continuity — Postgres advisory locks are session-scoped, so `pg_advisory_unlock` can fail on a different backend connection, causing `ActiveRecord::ConcurrentMigrationError: Failed to release advisory lock`. The unpooled URL bypasses PgBouncer entirely. If you see this error in Sentry, check that `DATABASE_URL_NEON_UNPOOLED` is set in the container (`references/secrets-in-production.md` has the length check).
- Make sure pending migrations are safe to run under traffic — strong_migrations will catch unsafe ones at deploy time.
- **`target failed to become healthy within configured timeout (30s)` right after a `== ... migrating` log line** means the migration outlasted the deploy timeout. It may still have finished, so read the database before retrying: the `strong-migrations-pg18` skill § "Keep large data backfills out of migrations".

## VM out-of-memory: silent SIGKILL, no Sentry/BetterStack trace

Symptom: a `kamal app exec` task (or in-Puma job) dies with **nothing in Sentry/BetterStack** — the SSH session just closes and nothing was written. Kamal reports it as `docker exit status: 137` with `Nothing written` on stdout and stderr: 137 is 128 + 9, a SIGKILL. With no swap, the kernel OOM-killer fires instantly and SIGKILLs the process; SIGKILL leaves no Ruby trace, hence the silent death.

Two surprises:

- **Kamal containers are uncapped by default.** `docker inspect <container> | grep -iA1 '"Memory"'` shows `"Memory": 0` = no cgroup limit, so the container can use *all* host RAM. "Raise the container's memory limit" is a non-lever (already unlimited); the levers are host RAM and swap.
- **A new Hetzner box has no swap** (e.g. 2 GB / 0 swap), so a full RAM has no cushion and OOM is immediate. `swapon --show` on the host says whether this box has one; if it prints nothing, add the swap file under "Fixes" below. A rebuilt box needs it again.

Diagnostic recipe (host shell):
```bash
sudo dmesg -T | grep -iE 'out of memory|killed process|oom-kill'        # names the killed proc + its peak RSS
free -h                                                                 # total RAM + swap
docker inspect $(docker ps -q -f label=role=web) | grep -iA1 '"Memory"' # cgroup cap? (0 = none)
```
The dmesg line gives the exact peak, e.g. `Killed process … (ruby) … anon-rss:1138108kB` (~1.1 GB); `global_oom` / `constraint=CONSTRAINT_NONE` confirms it was host RAM, not a cgroup limit.

Fixes, in order:
1. Reduce the task's peak memory (see § Memory-bounded bulk imports below).
2. Add swap as a cushion — cheap, reversible, and fine to keep permanently:
   - Check `df -T /` says `ext4` first; a swap file on btrfs needs extra steps.
   - `fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile` (+ `echo '/swapfile none swap sw 0 0' >> /etc/fstab` to persist).
   - Keep `vm.swappiness` low (`echo 'vm.swappiness=10' > /etc/sysctl.d/99-swappiness.conf && sysctl --system`), so the kernel moves idle memory out (the mostly idle Solid Queue processes) rather than the running job's.
   - With swap on, running short shows as slow responses on the uptime check while a heavy job runs, before anything is killed; `free -m` shows swap in use.
3. Temporarily resize the VM to a bigger plan for the one-time job, then scale back down (RAM/CPU resizes are reversible as long as the disk wasn't grown).

Note: with Solid Queue running **in Puma** (`SOLID_QUEUE_IN_PUMA`), moving heavy work to a background job gives **no** memory isolation — same process/container. Reduce memory or add RAM/swap.

What a background job can do is give memory back between steps. Ruby rarely returns freed memory to the system, so a long job doing many heavy steps in one process keeps growing. Split it into one job per step, and have each job run its step as a new process it starts and waits for: `Process.spawn(env, "bin/rails", "some:task")`, then `Process.wait2`, raising on a non-zero exit status or a signal. The step's memory goes back when it exits, and if the box does run out, the kernel kills the process using the most memory, which should be the step's rather than a Solid Queue worker. Solid Queue sees an ordinary job. Start a new process rather than `fork`: the worker runs other threads, and a forked copy of a process that runs threads can hang.

Solid Queue has no setting that restarts a worker after it grows (rails/solid_queue#262, open as of 2026-11-26). A worker can send itself `TERM` from `around_perform`, but that stops in-flight work within `shutdown_timeout`, so it is only safe for a worker with `threads: 1` serving a queue nothing else uses.

## Memory-bounded bulk imports / rake tasks

For a rake task or job that parses a large blob and bulk-inserts on a small VM:

- **One `JSON.parse` of a big file is the memory floor** — it materializes the whole array. Holding raw + a translated copy + a merged-for-`insert_all` copy is ~3× the dataset and OOMs a 2 GB box. **Stream translate→insert in slices** (`each_slice(5_000)`) so peak is the raw array plus one slice, not 3× the whole thing. (Bounding below the raw array needs a streaming parser like `oj`/`yajl` — rarely worth a gem for a one-time load; swap/resize is simpler.)
- **Measure the peak in development before running in production.** On macOS, `/usr/bin/time -l bin/rails some:task DRY_RUN=1` prints "maximum resident set size" in bytes; on Linux, `/usr/bin/time -v` prints "Maximum resident set size" in KB. A task that scores every row and then writes them all holds everything at once: in one fork a derived-data rebuild peaked at 3.07 GB and was killed on a 4 GB server, and loading, scoring and writing 200 units at a time, still inside one transaction, brought it to 0.97 GB with identical results (2026-11-14). The memory was the Ruby objects, not the transaction, which Postgres holds.
- **Log RSS at each stage** so a long run isn't silent and the peak is visible (Linux-only; nil on macOS dev):
  ```ruby
  def rss_mb
    File.read("/proc/#{Process.pid}/status")[/VmRSS:\s+(\d+)/, 1].to_i / 1024
  rescue StandardError
    nil
  end
  ```
- **Document the RAM requirement** in the task's header comment (e.g. "parses the full feed into memory; peaks ~1.5 GB; needs >2 GB free — the 2 GB prod VM needs a temporary resize or swap").
- **Rows held as ActiveRecord objects cost ~3 KB each** whatever their columns; plucked into a `Struct`, ~350 bytes. A preload of tens of thousands of rows is often the whole overrun on its own. The `rails-stack` skill's `references/gem-shortlist.md` § "Holding many rows in memory" has the measurements and the fork interaction.

## Other

- The Hetzner firewall leaves **port 22 open to the world on purpose** — GitHub Actions runner IPs rotate daily and can't be allowlisted, so locking it down breaks deploy SSH. Ports 80 and 443 are a different matter: they are restricted to Cloudflare's ranges, and that restriction is what makes `CF-Connecting-IP` trustworthy. `bin/check-origin-firewall` checks both halves.
- dartsass compiles CSS at image build time — if assets look wrong in production, check the Dockerfile `dartsass:build` step output in the Actions log.
