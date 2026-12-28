# Local-dev troubleshooting

Small grab bag of things that come up during and after Phase 1. Skill
itself doesn't need to walk through these proactively — surface them
when the symptom appears.

## Postgres (Docker)

The dev Postgres container is named after the project —
`<myapp>-postgres-dev`, not a bare `postgres-dev` — so that several
projects built from forty-dollar-rails on one Docker host don't share a data volume. Get the
name first; the commands below assume it's in `$PG`.

```bash
PG=$(docker ps -a --filter name=postgres-dev --format '{{.Names}}')
```

If `rails db:create` or any AR command can't reach Postgres:

```bash
docker ps | grep postgres       # is the container running?
docker restart "$PG"            # try a restart
docker logs "$PG"               # check Postgres startup logs
docker exec -it "$PG" psql -U postgres  # connect directly
```

`docker ps -a | grep postgres` (note `-a`) shows the container even if
stopped. If it doesn't exist at all, re-create it — the `docker run`
line is recorded in CLAUDE.md § Project environment.

If the user's Docker provider (Docker Desktop / Rancher Desktop /
Colima) isn't running, the user may need to launch it first — `docker
ps` will time out or return an error.

### Changing the container's port

A container's published port can't be edited, so remove the container and create
it again. The data is in the named volume, and the new container picks it up.

1. **Check the data is in a named volume.** This should print
   `volume playempire-pgdata`. If it doesn't, stop, because removing the container
   may delete the data:

   ```bash
   docker inspect "$PG" --format '{{range .Mounts}}{{.Type}} {{.Name}}{{end}}'
   ```

2. **Re-create it.** Run `docker stop "$PG" && docker rm "$PG"`, then the
   `docker run` line from CLAUDE.md § Project environment with the new port and
   the same volume. Keep the `127.0.0.1:` in front of the port: without it, other
   devices on the network can connect, and the password is `postgres`.
3. **Change every place the port is written:**
   - the default in `port:` in both the `development:` and `test:` blocks of
     `config/database.yml`, never in `default:`, which production inherits
   - the port and the `docker run` line in CLAUDE.md, and in the README.
     `git grep -n <old port>` finds any others.
4. **Check that both environments connect:** `bin/rails db:version` and
   `RAILS_ENV=test bin/rails db:version`.

Don't make the change only in `PLAYEMPIRE_DEV_DB_PORT`, which overrides
`database.yml`. It works on the machine that has the variable, nothing fails,
and every written copy of the port is wrong.

### Running specs when this checkout has no Postgres of its own

The template itself has no container, and another project's may hold the port.
Don't start or reuse that one. Run a temporary container, which is deleted when
it stops:

```bash
docker run -d --rm --name specs-tmp -e POSTGRES_PASSWORD=postgres \
  -p 127.0.0.1:5432:5432 pgvector/pgvector:pg18
until docker exec specs-tmp pg_isready -h localhost -q; do sleep 1; done
RAILS_ENV=test bin/rails db:create db:schema:load
bundle exec rake rspec:claude
docker stop specs-tmp
```

The first port has to be the one in `config/database.yml`.

## CSS not compiling

`bin/dev` watches and rebuilds via `dartsass:watch`. If it isn't
running (or you want a one-off compile), run dartsass directly:

```bash
bundle exec rails dartsass:build
```

If Sass errors aren't surfacing in the browser, check the foreman
output panel for the `css:` process — `bin/dev` interleaves both
streams, and Sass errors are usually obvious there.

## CSS changes never reach the browser, and nothing errors

Check `public/assets/` before anything else:

```bash
ls public/assets/
```

If it has files in it, that is the problem. Rails' static file server answers
from `public/` before Propshaft ever compiles anything in development, so a
precompiled `application-<hash>.css` sitting there is served for every request,
at the same digest, forever. Meanwhile `dartsass:watch` keeps rebuilding
`app/assets/builds/application.css` correctly — the source is fine, the build
is fine, and none of it is being served. There is no error and no warning, and
restarting `bin/dev` does not help, because the stale file is outside the
server process.

`public/assets/` is gitignored, so `git status` never mentions it. Anything
that runs `bin/rails assets:precompile` on the laptop leaves it behind —
including the prod-image test in the next section.

```bash
bin/rails assets:clobber    # removes public/assets/
bin/rails dartsass:build    # rebuild app/assets/builds/
```

Then restart `bin/dev`. Confirm against the actual HTTP response rather than
the source files: fetch the page, pull the digest out of the stylesheet link,
fetch that, and look for the rule you changed.

Run `assets:clobber` after any local precompile, for whatever reason.

## Testing the prod image locally (cross-arch)

Kamal builds `linux/amd64` for the Hetzner VM. On Apple Silicon
(arm64) hosts, the prod image won't run locally without explicit
platform selection. To test:

```bash
docker build --platform linux/amd64 -t myapp .
docker run --rm --platform linux/amd64 -e SECRET_KEY_BASE_DUMMY=1 -e DATABASE_URL=postgresql://dummy myapp
```

Buildx + qemu translation makes this slow (~5–10× native build), but
it surfaces precompile-step issues that would otherwise only appear
in CI/Kamal.

Skip this entirely if `uname -m` reports `x86_64` — same arch as the
VM, no platform flag needed.

## Devcontainers

`ls .devcontainer/` shows whether the project uses them. If it does:

- Reopen project in container: VS Code Command Palette → "Dev
  Containers: Reopen in Container".
- Inside the container, all `bin/*` commands work normally.
- The container provides its own Postgres (from `compose.yaml`) —
  the standalone `<myapp>-postgres-dev` container is unused.
- `vim` is not installed in the base image; add to
  `.devcontainer/Dockerfile`:
  ```dockerfile
  RUN apt-get update && apt-get install -y vim git && rm -rf /var/lib/apt/lists/*
  ```
- Set `EDITOR` in `.devcontainer/devcontainer.json`:
  ```json
  { "containerEnv": { "EDITOR": "vim" } }
  ```

## `EnvironmentMismatchError` running specs

```
ActiveRecord::EnvironmentMismatchError: You are attempting to modify
a database that was last run in development environment
```

This should not occur in normal use. If it does, the usual cause is
that the process is connected to the dev DB while running as
`RAILS_ENV=test` — investigate before reaching for a fix. Check
`ActiveRecord::Base.connection_db_config.database` (NOT
`database_configuration['test']['database']`, which only parses YAML)
to see the real connection. A stray `DATABASE_URL` in `.env` is the
classic offender — `.env` loads in both dev and test, and the URL
merges on top of `config/database.yml`.

`bin/rails db:environment:set RAILS_ENV=test` only rewrites the
`ar_internal_metadata` row — it silences the check without fixing the
connection. Only reach for it when the metadata is genuinely stale
(restored dump, mis-stamped DB), never as a first response.

Discipline that prevents the legitimate cases: migrate both envs
whenever migration work pauses.

```bash
rails db:migrate && rails db:migrate RAILS_ENV=test
```

## `AEAD authentication tag verification failed` booting test or CI

```
ActiveSupport::MessageEncryptor::InvalidMessage:
  AEAD authentication tag verification failed
```

Rails has a credentials file it cannot decrypt with the key it was handed.
It usually surfaces under `db:test:prepare`, so it reads as a database
problem; RuboCop still passes, because it never boots the app.

Two causes, same message. Which one it is depends on where you hit it:

**In CI** — the job is reading a stale key. Environment secrets reach only
jobs declaring `environment: production`; every other job reads *repository*
secrets. A `RAILS_MASTER_KEY` in both tiers means a rotation has to be applied
twice, and the test jobs fail while the deploy job succeeds. Compare the
last-updated dates:

```bash
gh secret list                      # repository tier
gh secret list --env production     # environment tier
```

**Locally** — a `RAILS_MASTER_KEY` is set in the environment. It wins over the
key file (`EncryptedFile` checks the env var first), so if the project has
per-environment credentials, the production key gets applied to
`config/credentials/test.yml.enc` and cannot decrypt it. Our `.env` loads in
development *and* test, so a line there reaches the test suite. Check with
`bin/secrets check RAILS_MASTER_KEY` and remove it — the key file is what
should be supplying this.

The lasting fix for the CI half is to stop giving CI the production key at
all — see `configuration.md` § Secrets for the per-environment credentials
arrangement.

## `bin/dev` won't start — EADDRINUSE on 5000

macOS AirPlay Receiver squats on port 5000, which foreman defaults to.
`bin/dev` should pass the project's port to foreman (`-p 3000` here, matching
the `PORT` fallback in `config/puma.rb`) — confirm the script has that
flag. (See `gems.md` § foreman.)

## Dev server won't die

`bin/dev` execs its real command, replacing its own process, so the string
`bin/dev` appears in no live command line and `pkill -f "bin/dev"` matches
nothing.

Identify the server by the port it holds, then signal its whole process group.
The port is the `PORT` fallback in `config/puma.rb` (3000 here):

```bash
WEB_PORT=$(grep -oE 'PORT", *[0-9]+' config/puma.rb | grep -oE '[0-9]+$')
PGID=$(ps -o pgid= -p "$(lsof -ti :"$WEB_PORT" -sTCP:LISTEN)" | tr -d ' ')
kill -TERM -"$PGID"     # note the leading '-' on the pgid: that means "the group"
```

foreman and every process it starts share one process group, so this reaches
the css watcher and the Solid Queue worker as well as puma. Signalling the
group is what makes this complete; the port lookup only has to find one member
to get there. Allow about a second — foreman forwards TERM, the children exit,
then foreman exits.

Use the group, not the parent. `ps -o ppid=` on the puma looks like it would
find foreman, but when foreman has already died its children reparent to PID 1,
and that is the pid you would then be signalling.

If nothing is listening on the port, or you don't know which port, fall back to
matching on the command line:

```bash
pkill -TERM -f "foreman: main"   # this project: bin/dev runs foreman with Procfile.dev
```

**This matches every project built from forty-dollar-rails on the machine**, not just this project's.
Prefer the port-and-group form when more than one is running.

### Why orphans happen, and checking for them

If foreman dies without forwarding signals — SIGKILL, a crash, or a `pkill`
pattern that matched a child instead — the children reparent to PID 1 and keep
running. puma holds the web port and its database connections, the Solid Queue
supervisor keeps firing recurring jobs and holds connections of its own, and
dart-sass watchers accumulate; the dart binary routinely outlives its
`dartsass:watch` parent even on a clean TERM.

A leftover puma or queue worker is what produces "database is being accessed by
other users" from `rails db:drop`. Stacked dart-sass watchers are what produce
CSS that rebuilds several times per save.

Once a process is orphaned it is no longer in a group you can find from the
port, so check for survivors rather than assuming one signal did it:

```bash
ps -eo pid,ppid,pgid,command | grep -E "foreman|puma|dartsass|solid-queue|dart-sass" | grep -v grep
# TERM anything still listed, by pid
```

## Database reset

```bash
rails db:reset                         # development: drop + create + load db/schema.rb + seed; runs no migrations
rails db:reset RAILS_ENV=test          # test
rails db:migrate:reset RAILS_ENV=test  # drop + create + run every migration, no seeds
```

`db:reset` builds from `db/schema.rb`, so a migration newer than it stays
pending; run `db:migrate` afterwards. To check that the migrations and
`schema.rb` agree, rebuild with `db:migrate:reset`: it rewrites
`db/schema.rb`, and `git diff db/schema.rb` should then show nothing.
(Checked against Rails 8.1.4's `databases.rake`, 2026-11-26.)

The development database holds working data, so ask before resetting or
dropping it. The test database holds nothing worth keeping.

If `db:drop` fails with "database is being accessed by other users," stop the dev
server first — § Dev server won't die, above.

## A backgrounded `rails runner` job looks dead to `pgrep`

`bin/rails runner path/to/script.rb` replaces its own command line with the **absolute path of the script and nothing else** — the words `ruby`, `bin/rails` and `runner` are gone. So checks like `pgrep -f ruby` report a running job as absent.

Capture the PID at launch and ask the kernel instead:

```bash
bin/rails runner foo.rb > foo.log 2>&1 &
echo $! > foo.pid

kill -0 "$(cat foo.pid)" && echo alive   # exit 0 means the process exists
ls -l foo.log                            # or: is the output still growing?
```

If all you have is a name, `pgrep -f <script-basename>` should match — but a zero result there means "didn't find it," not "it's gone."

## Your own Chrome won't open after a test run was interrupted

**Symptom (macOS):** launching Chrome.app shows no window, and Quit from the
Dock does nothing.

**Cause:** a headless Chrome left over from an interrupted browser test. System
specs (and scripts such as `view-dev-app`'s `look.rb`) drive the installed
Chrome.app, so a leftover test instance counts as "Chrome is already running".
macOS activates it instead of launching yours, and being headless it has
nothing to show. Your own profile is not involved.

Capybara shuts its browser down when a run ends normally. Leftovers come from
runs that are cut off — a test script or `rspec` stopped with `pkill`, SIGKILL,
a timeout, or a crash. The killed process and chromedriver go, and Chrome keeps
running under PID 1. (Seen on 2026-10-04 with macOS 26.6.2 and Chrome 154,
after `pkill -f` on a standalone Selenium script; which other ways of stopping a
run leave one behind has not been tested.)

**Find them.** A test instance carries `--enable-automation` and a throwaway
profile (`--user-data-dir=` under a temporary `scoped_dir`); your own Chrome
has neither:

```bash
ps -axo pid,ppid,command | grep "[G]oogle Chrome.app/Contents/MacOS/Google Chrome " | grep -- "--enable-automation"
```

**Stop them** by pid with plain `kill` (TERM). Chrome takes its helper
processes down with it within a second or so. Never `pkill` on "Chrome": that
also matches your own browser.

After interrupting any browser test, run the `ps` check rather than assuming
the kill cleaned up.

Optional prevention: point the driver at Chrome for Testing
(`options.binary = ...`). It is a separate app, so a leftover test instance
can't be mistaken for your Chrome. The cost is a download and a pinned version
to keep up to date.

## `kamal setup` keeps failing with the same error after I fixed it

Kamal 2 builds from a `git clone` of the repo into a temp directory
(`/var/folders/.../kamal-clones/<app>-<hash>/`), not from the working
tree. Uncommitted edits are absent from the build context, so the
"fixed" code never runs.

Confirm: `grep "kamal-clones" tmp/kamal_setup_*.log`. If you see the
path, your edits aren't in the image.

Fix: commit before each retry (`git add -A && git commit -m "wip"`
is fine — squash later). Or for iterative bring-up, set
`builder.context: .` in `deploy.yml` to use the working tree, then
remove that line once stable.

## `kamal setup` aborts instantly with "deploy lock already in place"

An interrupted `kamal setup` — killed by a command time limit, Ctrl-C,
a dropped connection — leaves a lock file on the VM at
`/root/.kamal/lock-<service>`. Kamal never cleans it up, and the next
attempt refuses to start.

The message names no owner and doesn't mention the earlier run, so it
reads like two deploys colliding. It usually isn't: the lock is held by
a process that already died. Confirm nothing is actually running —
`pgrep -fl kamal` on the laptop, expecting no output — then:

```bash
bundle exec kamal lock release
```

The underlying cause is worth heading off: `kamal setup` runs 8–15
minutes, which outlives both Claude's command time limit and the
2-minute cap on `!`-prefixed commands. Launch it detached so no time
limit applies, and read the log rather than watching the process:

```bash
nohup bundle exec kamal setup > tmp/kamal_setup_$(date +%Y%m%d_%H%M%S).log 2>&1 &
```

A bare trailing `&` is not enough — the process still dies with the
shell that launched it. `nohup` (or `setsid`) is what detaches it.

## `LoadError: cannot load such file -- vips` on first image variant

Symptom: a request that builds an Active Storage variant /
representation throws `LoadError: cannot load such file -- vips` (or
similar). The bundle is fine, the gem is in `Gemfile.lock`, but the
load fails.

Cause: `ruby-vips` is the Ruby binding; it needs the **OS-level
`libvips` library** to actually do anything. The Dockerfile installs
it for prod, but local dev requires a manual install:

```bash
# macOS
brew install vips

# Linux
sudo apt-get install libvips
```

Then restart `bin/dev`. No bundle reinstall needed.

Why this regressed: `image_processing` 2.x demoted `ruby-vips` from a
hard transitive dep to a soft one. A gem update can therefore
remove `ruby-vips` from the lockfile silently. forty-dollar-rails pins
`gem "ruby-vips"` explicitly to prevent this, but the OS-level
`libvips` is a separate axis — it must be installed at the OS,
independent of bundle state.

For what the production image can render once libvips is present —
which fonts it has, setting metadata, joining many frames without
running out of memory — see `image-processing.md`.

## `LoadError: cannot load such file -- benchmark` in a script or `rails runner`

Symptom: a one-off script that starts `require "benchmark"` fails, with
a warning ahead of the error that names railties:

```
warning: benchmark used to be loaded from the standard library, but is not part
of the default gems since Ruby 4.0.0. You can add benchmark to your Gemfile or
gemspec to fix this error. Also please contact the author of railties-8.1.3.1 to
request adding benchmark into its gemspec.
cannot load such file -- benchmark (LoadError)
```

Cause: `benchmark` is no longer a default gem as of Ruby 4.0. The
warning blames railties only because `bin/rails runner` is where the
`require` gets evaluated — railties is not at fault and there is
nobody to contact. The gem that needs the dependency is whatever you
are writing.

The message's own suggestion, adding `benchmark` to the Gemfile,
works, but taking on a dependency to time a throwaway script is the
wrong trade here. Use the monotonic clock instead:

```ruby
def ms
  t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  yield
  ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t) * 1000).round(1)
end
```

`CLOCK_MONOTONIC` is the better choice for measuring a duration in any
case — unlike wall-clock time, it does not jump when the system clock
is adjusted.
