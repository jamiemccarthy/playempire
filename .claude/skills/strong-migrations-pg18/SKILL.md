---
name: strong-migrations-pg18
description: Writing or fixing a Rails migration in this Postgres 18 + `strong_migrations` codebase. Load whenever creating a migration (`rails g migration`, hand-writing one under `db/migrate/`), debugging a `StrongMigrations::UnsafeMigration` error, adding an index or a NOT NULL column, batch-changing schema with `change_table`, backfilling data, a deploy that failed its health check while migrating, recovering from a migration that failed partway and now hits `PG::DuplicateColumn` on re-run, or troubleshooting `assets:precompile` failures during `docker build`. Use for blocked migrations or when strong_migrations complains.
---

# strong_migrations on Postgres 18

`strong_migrations` blocks migrations that take long locks, rewrite tables, or otherwise stall production. This skill catches the rejections that come up repeatedly in this codebase and gives you the safe form for each.

## How to think about it

`strong_migrations` does not understand intent — it pattern-matches against the migration source. If a pattern *could* be unsafe (even if your specific use is fine), it rejects. The fix is almost always to rewrite in a more explicit, more surgical form that the linter can prove is safe — not to bypass with `safety_assured`.

`safety_assured` is a real escape hatch, but it should be the last resort. The Postgres-18 era has safe forms for almost every common operation; if you're reaching for `safety_assured`, you've probably missed a simpler rewrite.

The configured target is **PG 18**, set in `config/initializers/strong_migrations.rb`. That unlocks the "safe in PG 11+" optimizations like adding a NOT NULL column with a default in one statement — but it doesn't relax the rules about index locking or `change_table` introspection.

## Rejection #1: bulk `change_table` for adding columns or indexes

`strong_migrations` can't introspect inside a `change_table do |t| ... end` block and so cannot verify the operations are safe. **It rejects the whole block.**

```ruby
# ❌ rejected
change_table :widgets do |t|
  t.jsonb :metadata, default: {}, null: false
  t.index :metadata, using: :gin
end
```

### Safe forms

For column additions, write each as a top-level `add_column`:

```ruby
# ✅ accepted
add_column :widgets, :metadata, :jsonb, default: {}, null: false
add_column :gadgets, :metadata, :jsonb, default: {}, null: false
add_column :items,   :metadata, :jsonb, default: {}, null: false
```

If you have many tables, list them. Repetition is fine — `strong_migrations` reads each line.

In PG 18 with `target_version: 18` set, `add_column :foo, :bar, :type, default: X, null: false` on a non-empty table is safe — Postgres stores the default as metadata, not by rewriting every row.

## Rejection #2: plain `add_index` (blocks writes)

`add_index` takes an `ACCESS EXCLUSIVE` lock on the table, which blocks reads AND writes for the duration of the build. On any table with meaningful traffic, this is a production outage.

```ruby
# ❌ rejected
add_index :widgets, :metadata, using: :gin
```

### Safe form: concurrent index in a transaction-less migration

```ruby
# ✅ accepted
class AddMetadataIndexToWidgets < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :widgets, :metadata, using: :gin, algorithm: :concurrently
  end
end
```

Two requirements, both needed:

- `disable_ddl_transaction!` at the migration class level. Postgres does not allow `CREATE INDEX CONCURRENTLY` inside a transaction, and Rails wraps each migration in one by default.
- `algorithm: :concurrently` on the `add_index` call. This tells Postgres to build the index without blocking writes (it scans the table in two passes and merges).

**Put nothing else in a migration that uses `disable_ddl_transaction!`.** The
flag removes the transaction from the whole migration, not only from the index.
Every other step in it — a backfill `execute`, `change_column_null`,
`remove_column` — commits as soon as it runs. If a later step raises (and
strong_migrations refusing a step counts), everything before it stays applied,
and the migration is **not** recorded in `schema_migrations`. Re-running then
fails on the first step with `PG::DuplicateColumn` or similar, and
`db:rollback` can't help, because Rails doesn't consider the migration to have
run.

So split it: the concurrent index goes in a migration of its own, and the other
steps go in an ordinary migration that keeps its transaction. A column and its
index created in one call (`add_reference ..., index: { algorithm:
:concurrently }`) split the same way — `index: false` in the first migration,
then `add_index ..., algorithm: :concurrently` in the second. The same index on
several tables is one migration per table.

If a transaction-less migration has already failed partway, check what actually
exists rather than assuming: `ActiveRecord::Base.connection.columns(:widgets).map(&:name)`,
`ActiveRecord::Base.connection.indexes(:widgets)`, and whether the version is in
`schema_migrations`. Remove the partial additions by hand, split the migration
as above, and run it again.

**Gotcha:** `CREATE INDEX CONCURRENTLY` can fail partway and leave an invalid index in place. If a concurrent migration fails, drop the partial index manually before retrying:

```sql
DROP INDEX CONCURRENTLY IF EXISTS index_widgets_on_metadata;
```

**Adding a *partial unique* index to back a conditional validator? Spell the
`where:` carefully.** A bare `IN` list and an explicit `::text` form are the
same predicate to Postgres but not to `database_consistency`, which compares
normalized strings — so the wrong spelling leaves the `schema_consistency` job
still reporting a missing index for an index that exists. The `rails-stack`
skill's `references/gems.md` § database_consistency has the measured
comparison and the matching validator change.

## Rejection #3: adding a NOT NULL column to a populated table

In older Postgres, adding a NOT NULL column required either a default (which rewrote the whole table) or a multi-step backfill. PG 11+ made `ALTER TABLE ADD COLUMN ... DEFAULT ... NOT NULL` safe (the default is stored as metadata for existing rows).

With `target_version: 18` set, `strong_migrations` allows the one-shot form:

```ruby
# ✅ accepted (PG 11+ with target_version configured)
add_column :widgets, :status, :string, default: "active", null: false
```

If `target_version` were missing or set to a version < 11, `strong_migrations` would force you into the three-step backfill dance. **Confirm** `config/initializers/strong_migrations.rb` has `config.target_version = 18` before adopting this pattern.

## Rejection #4: renaming or removing a column in use

Rails caches column metadata. If you rename a column the app is reading from, the running deploy crashes before the new code rolls out. `strong_migrations` rejects bare renames.

The safe pattern is multi-deploy:
1. **Deploy 1:** add the new column and a task to backfill it, write to both old and new, read from old.
2. Run the backfill task.
3. **Deploy 2:** switch reads to the new column.
4. **Deploy 3:** stop writing the old column and add it to `ignored_columns`.
5. **Deploy 4:** drop the old column.

**Two-deploy form**, when the column is nullable and written from one code path:

- **Deploy 1:** a migration adds the new column and copies the old one into it (`safety_assured { execute "UPDATE widgets SET new_col = old_col WHERE new_col IS NULL" }`, with a comment on table size). The code reads and writes only the new column and puts the old one in `ignored_columns`.
- **Deploy 2**, after deploy 1 is live: a migration copies again, then drops the old column; remove the `ignored_columns` line.

The second copy matters: between deploy 1's migration and the new container taking traffic, the old container keeps writing only the old column.

For low-traffic / personal-project speed, `safety_assured` is acceptable here if downtime is OK — but be explicit in the migration's comment that you've accepted the trade-off.

A worked variant of this dance — replacing a plaintext `users.email_address` column with a `NOT NULL` FK to a new `email_addresses` table (add the FK `validate: false` → backfill → validate → `change_column_null`), across three rollback-safe deploys — is in the `rails-authentication` skill's `references/email_addresses.md` § Retrofitting. The load-bearing rule there is the same as below: never bundle the column drop into the same deploy as the read/write switch-over.

### Dropping (not renaming) a column: `ignored_columns` first

Rails reads a table's columns at boot and treats every one as a model
attribute, then references them in the SQL ActiveRecord generates for the model
(`SELECT "widgets"."old_col", ...`, inserts, updates). The instant a migration
drops a column the still-running app is emitting that column name in its SQL,
which Postgres now rejects — every query against the model errors until Rails
restarts. Declaring `ignored_columns` makes Rails behave as if the column
already doesn't exist, so it stops naming it in SQL:

```ruby
class Widget < ApplicationRecord
  self.ignored_columns += %w[old_col]
end
```

This is the **two-deploy** dance for a column drop:

- **Deploy 1:** add `ignored_columns` for the columns to be removed (code only,
  no migration). The running app stops emitting SQL that references them.
- **Deploy 2:** the migration drops the columns. Safe now — no running code
  references them, so the drop can't invalidate in-flight SQL.
- **Any later deploy:** once the columns are gone in every environment, the
  `ignored_columns` line can be removed.

This is the column-level instance of the general rule in "Ordered deploys"
below — gate Deploy 2 on Deploy 1 actually being live in production, not just
committed.

### Renaming a table: leave a view under the old name for one deploy

`rename_table` breaks the still-running old container the same way a column
rename does: its SQL names the old table. Two deploys:

- **Deploy 1:** rename the table and leave a plain view under the old name;
  rename the model (or set `self.table_name`).

  ```ruby
  def up
    safety_assured do
      rename_table :feed_entries, :rss_entries
      execute "CREATE VIEW feed_entries AS SELECT * FROM rss_entries"
    end
  end

  def down
    safety_assured do
      execute "DROP VIEW feed_entries"
      rename_table :rss_entries, :feed_entries
    end
  end
  ```

- **Deploy 2**, after deploy 1 is live: `safety_assured { execute "DROP VIEW IF EXISTS feed_entries" }`,
  then re-dump `db/schema_cache.yml`, which listed the view as a table while it
  existed.

Postgres reads, inserts, updates and deletes through a view over a single table
without any extra setup, and a unique index on the table still raises
`RecordNotUnique` for an insert made through the view (checked on Postgres 18,
2026-10-31, with an Active Record class pointed at the view the way the old
container's would be). The view is not written to `schema.rb`, which is fine:
only the outgoing container uses it.

Not checked: `INSERT ... ON CONFLICT` (`upsert` / `insert_all` with
`unique_by:`) through the view. If the old code writes the table that way, test
it before relying on the view.

## Rejection #5: `add_foreign_key` as a standalone statement

A standalone `add_foreign_key` acquires a `SHARE ROW EXCLUSIVE` lock on **both**
tables and validates existing child rows. `strong_migrations` flags it — and it
can't introspect row counts, so it fires even when the child table was just
created in the same migration and is provably empty.

### Safe form: declare the FK inline in `create_table`

A foreign key declared *inside* `create_table` is part of creating a brand-new
table, so `strong_migrations` accepts it without complaint — no `safety_assured`:

```ruby
# ✅ accepted — FK is part of the CREATE
create_table :post_deliveries do |t|
  t.references :user, null: true, foreign_key: { on_delete: :nullify }
  # ... other columns ...
end
```

Reach for this first. It covers the common nullable-FK / `on_delete:` cases.

### When the standalone `add_foreign_key` is unavoidable

Sometimes you can't declare it inline — e.g. a circular reference, or the
referenced table is created later in the same migration. If the child table was
just created here (empty), `safety_assured` is the right call: the canonical
`validate: false` + separate `validate_foreign_key` two-step exists to avoid a
long validation scan, which is pointless against zero rows.

```ruby
create_table :post_deliveries do |t|
  t.bigint :user_id
end

# safe: table was just created in this migration, no existing rows to validate or lock
safety_assured { add_foreign_key :post_deliveries, :users, on_delete: :nullify }
```

For a standalone FK on an **already-populated** table, don't use
`safety_assured` — use the real safe rewrite:

```ruby
# migration 1
add_foreign_key :post_deliveries, :users, validate: false
# migration 2 (separate)
validate_foreign_key :post_deliveries, :users
```

When the column is new too, write it as `add_column` plus `add_foreign_key`, not
`add_reference ..., foreign_key: { validate: false }`:

```ruby
# migration 1
add_column :posts, :archived_by_id, :bigint
add_foreign_key :posts, :users, column: :archived_by_id, on_delete: :nullify, validate: false
# migration 2 (separate, with disable_ddl_transaction!)
add_index :posts, :archived_by_id, algorithm: :concurrently
# migration 3 (separate)
validate_foreign_key :posts, :users, column: :archived_by_id
```

The `add_reference` form applies cleanly but can't be rolled back once the key
has been validated. Its rollback looks for a foreign key that still has
`validate: false`, finds none, and stops with `ArgumentError: Table 'posts' has
no foreign key for users`. Rolling back `validate_foreign_key` first doesn't
help, because it leaves the key validated. The `add_column` + `add_foreign_key`
form rolls back either way. `add_reference ..., foreign_key: true`, with no
`validate: false`, is unaffected. (Checked on Rails 8.1.3 against Postgres 18,
2026-10-27.) Step 2 of "Verifying the migration" below only catches this if you
roll back after the validating migration has run.

## Rejection #6: `add_check_constraint` on an existing table

Adding a check constraint makes Postgres check every existing row while reads
and writes are blocked, so `strong_migrations` rejects a plain
`add_check_constraint` on a table that already exists. The accepted form is two
migrations:

```ruby
# migration 1 — new rows are checked at once; existing rows aren't scanned
add_column :imports, :status_before_pause, :string
add_check_constraint :imports, "status_before_pause IN ('pending', 'running')",
                     name: "imports_status_before_pause_values", validate: false

# migration 2 (separate) — checks existing rows without blocking writes
validate_check_constraint :imports, name: "imports_status_before_pause_values"
```

On a new table, declare it inside `create_table`, which `strong_migrations`
accepts as is (the same reasoning as the inline foreign key in Rejection #5):

```ruby
create_table :order_lines do |t|
  t.integer :quantity, null: false
  t.check_constraint "quantity > 0", name: "order_lines_quantity_positive"
end
```

Always pass `name:`. The generated name is `chk_rails_<hash>`, which tells the
reader of a constraint-violation error nothing.

The usual reason to add one: `database_consistency`'s
`NumericalityConstraintChecker` fails a model with a bounded numericality
validator (`greater_than: 0`, `less_than:`, `in:` and the like) and no CHECK
constraint on the column, because anything that skips validations can write
the bad value. A bare `numericality: { only_integer: true }` doesn't trigger it.
(strong_migrations 2.8.0 and database_consistency 3.0.11, checked 2026-10-27.)

## The `assets:precompile` failure during `docker build`

Not a `strong_migrations` issue per se, but it bites in adjacent territory and the fix lives in the same neighborhood. During `docker build`, the Dockerfile's `assets:precompile` step runs in a context without database credentials. Rails 8 needs to determine the adapter before it can boot the application, and without `DATABASE_URL` it aborts.

The fix is to provide a dummy `DATABASE_URL` *and* the standard `SECRET_KEY_BASE_DUMMY=1` flag during precompile:

```dockerfile
RUN SECRET_KEY_BASE_DUMMY=1 DATABASE_URL=postgresql://dummy bin/rails assets:precompile
```

Both vars are required. `SECRET_KEY_BASE_DUMMY` tells Rails not to demand a real key; `DATABASE_URL=postgresql://dummy` gives it enough of a URL to resolve the adapter (the URL is never connected to). Without `DATABASE_URL` the build fails with `ActiveRecord::AdapterNotSpecified`.

This is already in place in this project's Dockerfile; the note is here so you recognize the failure mode if it ever resurfaces.

## When `safety_assured` is justified

A short list of cases where `safety_assured` is the right answer:

- The table is **empty** (a fresh migration in early development).
- The change is **only run in test/dev** (a fixture-setup migration).
- The operation is genuinely safe in your specific case and the lint is a false positive — and you can articulate *why* in a comment.

Wrap the unsafe statement, not the whole migration:

```ruby
def change
  safety_assured do
    execute "ALTER TABLE ..."  # the specific thing strong_migrations flagged
  end
end
```

Add a comment explaining the reasoning. A bare `safety_assured` with no justification is a foot-gun for the next person reading the file.

## Never reference an ActiveRecord model class inside a migration

A migration runs against the schema as it was at migration time, but it loads
model classes as they exist in the *current* working tree. If a model is later
renamed, removed, or its table diverges, re-running `db:migrate` (fresh clone,
new developer, CI, production deploy) raises `NameError` or — worse — runs a
silent wrong-table query. Use raw SQL, which is immune to model lifecycle:

```ruby
# ❌ fragile — breaks if Widget is later renamed/deleted
def up
  Widget.delete_all
  change_column :widgets, :weight, :decimal, precision: 4, scale: 1
end

# ✅ safe — raw SQL doesn't depend on the model class
def up
  safety_assured { execute "DELETE FROM widgets" } # small table; no long lock
  safety_assured { change_column :widgets, :weight, :decimal, precision: 4, scale: 1 }
end
```

strong_migrations rejects every bare `execute`, whatever the SQL, because it
can't see inside it ("Strong Migrations does not support inspecting what
happens inside an execute call", strong_migrations 2.8.0). So raw SQL always
goes in `safety_assured`, with a comment saying why it is safe — usually the
table's size and how long the statement holds its lock. The same goes for
changing a column's type (`change_column ..., using:`): on a table of a few
rows, `safety_assured` with a comment is fine; on a populated one, add a new
column, backfill it, and switch over instead.

Reach for `safety_assured { execute "DELETE FROM ..." }` or `connection.truncate(:widgets)`. The
same applies to *any* model method call in a migration — scopes, callbacks,
validations all evolve independently of the migration and can't be trusted.

## Keep large data backfills out of migrations

`bin/docker-entrypoint` runs `db:prepare` before Puma starts, and Kamal's
deploy timeout (30 seconds by default) is already counting. A migration that
runs longer than about 25 seconds fails the deploy with `target failed to become
healthy within configured timeout (30s)`, and the old container keeps serving.
On one site, filling one column on 111,000 rows from a `jsonb` column took 24
seconds on Neon (2026-11-29).

- **Backfilling more than a few tens of thousands of rows goes in a rake task**,
  batched by id, run after the deploy:
  `bundle exec kamal app exec --reuse 'bin/rails some:task'`. The migration only
  adds the column.
- **Code that reads the new column has to accept null** until the task has run,
  or the feature that needs it waits for the next deploy.
- **After a deploy fails this way, read the database before retrying.** The
  migration may have finished anyway: the entrypoint is a bash script that
  doesn't pass on `docker stop`'s SIGTERM, so the migration runs on until Docker
  kills the container, 10 seconds later by default. Check `schema_migrations`,
  the columns, and `pg_index.indisvalid` for a concurrent index. If it did
  finish, running the deploy again finds nothing to migrate and starts normally.
- Raising `deploy_timeout` in `config/deploy.yml` (a top-level key, Kamal 2.12)
  also works, but then a container that really can't start takes that much longer
  to be reported.

## Ordered deploys: gate on deploy confirmation, not just commit

Some changes need two sequential production deploys because migration B depends
on migration A already being live. The canonical case is removing a model and
its table:

- **Deploy 1:** migration removes all references from application code; the
  model class still exists; no schema change.
- **Deploy 2:** migration drops the table; the model class is deleted.

When work falls into this pattern, write and commit step 1, then **stop and use
`AskUserQuestion`** to confirm the first deploy actually reached production
before writing step 2. Don't bundle both migrations into one changeset — the
second fails on any environment that skips the first (fresh clone, CI,
rollback). The mirror image applies when *adding* a model: don't reference the
new class in a migration until the migration that creates its table has been
deployed and the model file exists in the deployed codebase.

## Quick reference — what to reach for

| You want to | Use |
|---|---|
| Add a JSONB column with a default | `add_column :table, :col, :jsonb, default: {}, null: false` (PG 18 safe) |
| Add a GIN index | `disable_ddl_transaction!` + `add_index ..., algorithm: :concurrently` |
| Add a concurrent index alongside other schema changes | Two migrations: the index alone with `disable_ddl_transaction!`, the rest in an ordinary one |
| Add the same column to multiple tables | One top-level `add_column` per table, no `change_table` block |
| Add NOT NULL to a populated table | `add_column ..., default: X, null: false` (PG 18 safe) |
| Rename a column on a running app | Multi-deploy: add → dual-write → switch reads → drop; two deploys if the column is nullable and written from one place |
| Rename a table on a running app | Rename + a view with the old name; drop the view next deploy |
| Add a foreign key on a new table | Declare inline in `create_table` (`t.references ..., foreign_key: {...}`) — no `safety_assured` |
| Standalone `add_foreign_key`, empty table | `safety_assured { add_foreign_key ... }` (validation is moot on zero rows) |
| Standalone `add_foreign_key`, populated table | `add_foreign_key ..., validate: false`, then `validate_foreign_key` in a later migration |
| New FK column on a populated table | `add_column` + `add_foreign_key ..., validate: false`, then `validate_foreign_key` — not `add_reference ..., foreign_key: { validate: false }`, which can't roll back once validated |
| Add a check constraint to a populated table | `add_check_constraint ..., name: "...", validate: false`, then `validate_check_constraint` in a later migration |
| Add a check constraint on a new table | `t.check_constraint "...", name: "..."` inside `create_table` |
| Drop an index | `remove_index :table, name: "..."` (cheap; no special form) |
| Drop a column on a running app | Two deploys: add `ignored_columns` first, drop the column second |
| Delete/truncate rows in a migration | `safety_assured { execute "DELETE FROM table" }` with a comment on why it is safe — never `Model.delete_all` |
| Backfill a small table with raw SQL | `safety_assured { execute "UPDATE ..." }` with a comment on why it is safe (table size, lock) |
| Backfill more than a few tens of thousands of rows | A batched rake task run after the deploy, not a migration |
| Drop a model + its table | Two deploys: remove code refs first, drop table second; confirm deploy 1 is live before writing deploy 2 |

## Verifying the migration before committing

1. Run `bin/rails db:migrate` locally and confirm it applies cleanly.
2. Run `bin/rails db:rollback` and confirm `down` works (or that `change` is reversible).
3. Re-apply with `bundle exec rails db:migrate`.
4. **Migrate the test env too**: `bundle exec rails db:migrate RAILS_ENV=test`. Skipping this leaves the test DB on the old schema; specs blow up with missing columns or run against stale validators. The `rspec:claude` rake task does NOT auto-migrate. **Discipline: migrate both envs whenever migration work pauses, regardless of whether you're about to run specs.** Then run `bin/rails db:schema:dump`. Migrating the test database rewrites `db/schema.rb` from it, and that database was loaded from `schema.rb` rather than built by migrations, so Postgres can spell the same check constraint differently (`ARRAY[('x'::character varying)::text, ...]` against `(ARRAY['x'::character varying, ...])::text[]`) and an unrelated line lands in the diff. Dumping from development last avoids that (Rails 8.1.4.1, Postgres 18, checked 2026-12-16).
5. **Refresh the schema cache**: `bundle exec rails db:schema:cache:dump`. Writes `db/schema_cache.yml`, which Rails consults at boot to skip per-class introspection queries; commit it with the migration. If you skip this, Rails notices the cache's schema version doesn't match the database's and ignores the whole file, printing "Ignoring db/schema_cache.yml because it has expired" on every boot (Rails 8.1.3, checked 2026-10-31). Nothing errors, so a forgotten dump goes unnoticed, and the cache saves nothing — in production, the boot-time table queries it exists to skip. `spec/config/schema_cache_spec.rb` fails when the cache's version differs from `db/schema.rb`'s, so CI catches it. The dump's diff renumbers YAML anchors throughout the file (`&1` becoming `&3`) and flips some defaults between quoted and unquoted; that's expected, so commit it as is rather than looking for what changed.
6. Run the spec suite — schema changes can break factories, fixtures, and serializers in non-obvious ways.

**`db/schema.rb` can show hundreds of reordered column lines that the migration didn't cause.** Rails 8.1.0–8.1.3 wrote each table's columns in alphabetical order; 8.1.4 went back to writing them in the order the database holds them (its Active Record CHANGELOG: alphabetical order "creates improper production tables when using `db:prepare`"). A database built by running migrations holds columns in the order they were added, so the first dump from one after upgrading reorders every table that a sort had changed. A database loaded from an alphabetical `schema.rb` holds them alphabetically and dumps unchanged — the template's own test database does (checked 2026-11-22 on Rails 8.1.4.1). The reorder is expected: commit the dump as it comes, after checking it with

```bash
diff <(git show HEAD:db/schema.rb | sort) <(sort db/schema.rb)
```

which should list only the migration's own changes and the version line. Don't hand-edit the file back to alphabetical order; every later dump will undo it.

If you're touching a large table (>100k rows in production), also test on a dump of production data locally before deploying. The "safe in PG 11+" optimizations are about lock behavior, not about query plans — a new index can still take minutes to build concurrently on a 50M-row table, and you want to know that before kicking it off in production.
