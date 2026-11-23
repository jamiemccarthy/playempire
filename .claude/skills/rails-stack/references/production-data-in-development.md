# Copying production data into development

How to bring a copy of some production tables into the laptop's development
database without any step being able to write to production, and without the
production database's address ever leaving the production container. Worked
out in one fork for its public source-data tables (2026-11-14); the shape is
generic to this stack (Rails 8, Postgres, Kamal, Neon).

## When it's appropriate

Only for tables with no personal data, and only with the owner's standing
permission written down. Users, sessions, email addresses and anything encrypted
stay out: copying them would put personal data on a laptop, and encrypted
columns wouldn't decrypt under development's keys anyway. Name the tables by a
prefix or an explicit list. Never use "everything except".

## The route: dump inside the production container, then fetch the file

The only command that touches the production database is `pg_dump`, run inside
the running web container by `kamal app exec --reuse`. It reads the database
address from the container's own environment, so the address is never on the
laptop, in a laptop command line, or in the transcript. SSH then fetches the
finished file. Nothing on the laptop ever connects to production.

```
laptop: bundle exec kamal app exec --reuse bin/prod-data-dump → pg_dump in the container writes /tmp/prod_data.dump
laptop: ssh <host> docker exec <container> cat /tmp/...     → the file streams to tmp/prod_data/<stamp>/
laptop: bundle exec kamal app exec --reuse 'bin/prod-data-dump --clean' → removes the container's copy
laptop: bin/rails localdev:import                          → reads only the file, connects only to development
```

It is slower than a dump straight to the laptop, and it uses the production
host's disk and CPU while it runs. Both are accepted: the point is that
production's credentials stay where they already are.

### `pg_dump` in the image must be at least the server's major version

An older `pg_dump` refuses to dump a newer server. The `Dockerfile` installs
`postgresql-client-${PG_MAJOR}` from the PostgreSQL project's apt repository,
with `ARG PG_MAJOR=18`, because Debian's own `postgresql-client` is a major
behind (17 on trixie, which `ruby:4.0.10-slim` is built on, checked
2026-11-22). Before the first dump, compare
`bundle exec kamal app exec --reuse 'pg_dump --version'` with the server's
`SHOW server_version` (from `bin/rails dbconsole` in the container); if the
server has moved to a newer major, bump `PG_MAJOR` and deploy first.

### The dump script, deployed with the app

Quoting a multi-step shell command through `kamal app exec` is fragile (see the
`deploy-and-verify` skill's `references/kamal-exec.md`: Kamal expands `${VAR}`
on the VM, not in the container). A short script committed to the app avoids
all of it, because it runs entirely inside the container:

```sh
#!/usr/bin/env sh
# bin/prod-data-dump — runs INSIDE the production container:
#   bundle exec kamal app exec --reuse bin/prod-data-dump          # write /tmp/prod_data.dump
#   bundle exec kamal app exec --reuse 'bin/prod-data-dump --clean' # remove it
set -eu
out=/tmp/prod_data.dump

if [ "${1:-}" = "--clean" ]; then rm -f "$out" "$out.partial"; exit 0; fi

# The direct (unpooled) endpoint: a pooler doesn't pass startup options, so
# the read-only setting below wouldn't apply, and libpq would then refuse.
: "${DATABASE_URL_NEON_UNPOOLED:?is not set in this container}"

PGOPTIONS="-c default_transaction_read_only=on" \
PGTARGETSESSIONATTRS=read-only \
  pg_dump --dbname="$DATABASE_URL_NEON_UNPOOLED" \
    --format=custom --data-only --no-owner --no-privileges \
    --lock-wait-timeout=30s \
    --table='public.source_*' --table=public.schema_migrations \
    --file="$out.partial"

mv "$out.partial" "$out"
ls -l "$out"
```

- `: "${NAME:?...}"` stops with the name when the variable is missing, never a
  value.
- The address does appear in `pg_dump`'s arguments inside the container, where
  only root on the host could see it, and root on the host can already read the
  container's environment.
- `--lock-wait-timeout` keeps a dump from queueing behind a deploy's migration,
  which would make everything behind it wait too.
- `schema_migrations` goes in the dump so the import can compare migrations
  without asking production again.
- Writing to `.partial` and renaming at the end means a half-finished dump
  never looks complete.
- Before the first run, check the host has room: the container's `/tmp` is on
  the VM's disk. A custom-format dump is compressed and usually much smaller
  than the database.

### Fetching the file

The container's name comes from Kamal's labels; one web host is assumed:

```sh
ssh <user>@<host> "docker exec \$(docker ps -q -f label=service=<service> -f label=role=web | head -1) cat /tmp/prod_data.dump" \
  > tmp/prod_data/<stamp>/data.dump.partial \
  && mv tmp/prod_data/<stamp>/data.dump.partial tmp/prod_data/<stamp>/data.dump
```

`<host>`, `<user>` and `<service>` are `servers.web`, `ssh.user` (default
`root`) and `service` in `config/deploy.yml`. `ssh` carries the bytes as they
are, which `kamal app exec`'s own output does not reliably do for binary data.
Then remove the container's copy with `bundle exec kamal app exec --reuse 'bin/prod-data-dump --clean'`.

**Keep downloads until they're explicitly deleted.** Make three tasks
(download, import, delete a local copy), with the main task running the first
two. A kept download lets you re-import, compare copies, or back out. `tmp/` is
gitignored.

## Read-only, four ways

The dump is the only step that touches production. Make every layer
independent, so that one failing doesn't make writing possible:

1. **Server side:** `PGOPTIONS="-c default_transaction_read_only=on"` starts
   the session with every transaction read-only unless something explicitly
   turns that off, and `pg_dump` doesn't.
2. **Client side:** `PGTARGETSESSIONATTRS=read-only` (libpq 14+) checks the
   session's `default_transaction_read_only` after connecting and **refuses the
   connection** if it isn't on. That turns a silently ignored layer 1 into a
   hard failure.
3. **The tool:** `pg_dump` runs its single transaction `READ ONLY` and issues
   only `SELECT` and `COPY ... TO`.
4. **Structure:** only `bin/prod-data-dump` ever uses the production address,
   and it runs only `pg_dump`. The import reads only the file and connects only
   to development.

A fifth layer is a database role that can only read (`GRANT
pg_read_all_data`), with its own URL added to the container as another Kamal
secret (the `deploy-and-verify` skill's `references/secrets-in-production.md`
lists the places a new one goes). Not every hosted plan exposes role management
(one fork's Neon plan didn't, 2026-11-14), so treat it as optional: have the
script prefer it when it's set.

**Prove it before trusting it.** One-off probes in the container, with the same
settings as the dump (checked on Postgres 18, 2026-11-22):

| Probe | Must report |
|---|---|
| `SHOW default_transaction_read_only; SHOW transaction_read_only` with both settings | `on`, `on` |
| `CREATE TEMP TABLE probe (x int)` with both settings | `cannot execute CREATE TABLE in a read-only transaction` |
| `SELECT 1` with only `PGTARGETSESSIONATTRS=read-only` | refuses to connect: `session is not read-only` |

Run them through a second small script, or one `--probe` mode of the dump
script, so they too never need the address outside the container.

## The import: one transaction, checks before COMMIT

Guard first: refuse unless `Rails.env.development?`, the host is
`localhost`/`127.0.0.1`/`::1`, and the database name ends in `_development`.
Clear every inherited `PG*` variable (`PGHOST`, `PGSERVICE`, `PGOPTIONS` and the
rest) in the environment of each `psql` and `pg_restore` the task starts, so
one left in someone's shell can't send a command to the wrong database.
`pg_restore` must be at least the same major version as the `pg_dump` that
wrote the file; the development Postgres container has one.

1. **Migrations:** extract the dump's `schema_migrations` (`pg_restore
   --data-only --table=schema_migrations --file=- dump`, then parse the `COPY`
   rows) and refuse if production has migrations development hasn't run.
   Development being *ahead* is normal while a migration waits to deploy;
   report it and go on, since a column development dropped, or made NOT NULL,
   fails the load by itself.
2. **Foreign keys:** a partial table selection must keep tables linked by a
   foreign key together (`TRUNCATE` refuses otherwise, and ids would point at
   nothing). Check the selection against `pg_constraint`.
3. **One `psql` session, one transaction**, built from three parts piped into
   `psql --no-psqlrc --quiet --output=/dev/null --set=ON_ERROR_STOP=1`:
   - **Header:** `SET lock_timeout = '30s'` (fail fast if a running dev server
     holds a lock, and tell the user to stop it), `BEGIN`, snapshot what
     development might lose into `ON COMMIT DROP` temp tables, then `TRUNCATE`
     every selected table in one statement.
   - **Body:** `pg_restore --data-only --disable-triggers
     --use-list=<filtered TOC> --file=- dump`, streamed in.
     `--disable-triggers` lets tables load in any order despite foreign keys;
     it needs a superuser, which the development container's `postgres` user
     is. Filter the TOC (`pg_restore --list`) to the `TABLE DATA` entries you
     want.
   - **Footer:** fix-ups, checks, `setval` for each id sequence
     (`setval(seq, COALESCE(max(id), 1), max(id) IS NOT NULL)`), then `COMMIT`.

   If `pg_restore` fails, write `ROLLBACK` instead of the footer. If `psql`
   dies, Ruby gets `Errno::EPIPE`: rescue it and report. Either way development
   keeps its old copy, because nothing commits.
4. **`pg_restore`'s SQL empties `search_path`** (`SELECT
   pg_catalog.set_config('search_path', '', false)`), so everything in the
   footer must be schema-qualified (`public.table`, `pg_temp.snapshot`).
5. **Build the footer before starting `psql`.** Once `psql` holds the
   `TRUNCATE` locks, any catalog query from the Rails process's own connection
   (`connection.columns(t)`, `pg_get_serial_sequence`) waits on `psql`, while
   `psql` waits on Ruby to send the footer. The fork that built this hung on its
   first run this way and was rolled back by ending the backend.
6. **References to production's users:** columns such as `decided_by_id` hold
   production's user ids, which in development name nobody, or the wrong
   person. Set them to NULL in the footer; the foreign key already allows it if
   it was declared `on_delete: :nullify`.
7. **What development would lose.** Development can hold work production
   lacks: rows made while testing, or a fuller history from a one-off download.
   Snapshot those rows before the `TRUNCATE`. After the load, compare in a `DO`
   block, **collect every finding into an array**, then `RAISE EXCEPTION` once
   with all of them; raising at the first finding hides the rest. An override
   (`REPLACE_DEV_DATA=1`) turns the exception into a `RAISE NOTICE`. The
   exception rolls everything back.
8. After `COMMIT`: `ANALYZE` each table, print row counts before and after,
   rebuild cheap derived data, and **print** the commands for expensive
   rebuilds (hours, or anything that writes to storage) rather than running
   them. Say that in-memory caches in a running dev server need a restart.

## Testing it without production

- Unit-test the pure parts: TOC parsing, `COPY`-row parsing, the foreign-key
  check, the development-only guard.
- **Round trip before the first real run:** dump development's own tables in
  the same format into a fake download directory, then import it. Row counts
  must match exactly and sequences must equal `max(id)`. That exercises the
  whole transaction against real volumes, and the dump doubles as a backup of
  development's copy. Stopping a load partway on purpose (end `psql`'s backend
  with `pg_terminate_backend`) proves the rollback.

## Smaller things

- Keep the import's helper class out of production's eager load: put it in
  `lib/localdev/`, add `localdev` to `config.autoload_lib(ignore: ...)`, and
  `require` it from the rake task and the spec.
- Brakeman flags SQL built by interpolation even from trusted names. Quote each
  value where it's used: `connection.quote("public.#{t}")`, and
  `connection.quote_table_name(t)` inside a per-table loop. A `quote_table_name`
  buried in a larger `map`/`join` expression still gets flagged.
- Quiet the logger (`SemanticLogger.default_level = :warn`) before a long
  import. Development's debug logging of a multi-gigabyte load is large.
- Tables that keep a revision history per row can hold versions in development
  that production never saw, if development ever downloaded from the original
  source itself. Compare the two copies before replacing development's.
