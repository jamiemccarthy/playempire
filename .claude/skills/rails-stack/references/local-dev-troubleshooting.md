# Local-dev troubleshooting

Small grab bag of things that come up during and after Phase 1. Skill
itself doesn't need to walk through these proactively — surface them
when the symptom appears.

## Postgres (Docker)

If `rails db:create` or any AR command can't reach Postgres:

```bash
docker ps | grep postgres       # is the container running?
docker restart postgres-dev     # try a restart
docker logs postgres-dev        # check Postgres startup logs
docker exec -it postgres-dev psql -U postgres  # connect directly
```

`docker ps -a | grep postgres` (note `-a`) shows the container even if
stopped. If it doesn't exist at all, re-run the `docker run` from
Phase 1 step 5.

If the user's Docker provider (Docker Desktop / Rancher Desktop /
Colima) isn't running, the user may need to launch it first — `docker
ps` will time out or return an error.

## CSS not compiling

`bin/dev` watches and rebuilds via `dartsass:watch`. If it isn't
running (or you want a one-off compile), run dartsass directly:

```bash
bundle exec rails dartsass:build
```

If Sass errors aren't surfacing in the browser, check the foreman
output panel for the `css:` process — `bin/dev` interleaves both
streams, and Sass errors are usually obvious there.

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

If the user picked devcontainers (D0.3 = yes):

- Reopen project in container: VS Code Command Palette → "Dev
  Containers: Reopen in Container".
- Inside the container, all `bin/*` commands work normally.
- The container provides its own Postgres (from `compose.yaml`) —
  the standalone `postgres-dev` container is unused.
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

## `bin/dev` won't start — EADDRINUSE on 5000

macOS AirPlay Receiver squats on port 5000, which foreman defaults to.
`bin/dev` should pass `-p 3000` to foreman to dodge this — confirm the
script has that flag. (See `gems.md` § foreman.)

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
hard transitive dep to a soft one. A dependabot bump can therefore
remove `ruby-vips` from the lockfile silently. rails-base pins
`gem "ruby-vips"` explicitly to prevent this, but the OS-level
`libvips` is a separate axis — it must be installed at the OS,
independent of bundle state.
