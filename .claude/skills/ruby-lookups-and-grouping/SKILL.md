---
name: ruby-lookups-and-grouping
description: Building a hash keyed on a field, looking a record up by an id, or reducing many rows to one value — and getting a plausible wrong answer instead of an error. Load when writing `to_h`, `index_by`, `Hash[]`, `group_by`, `find_by`, `find_each` over an ordered relation, or any code that turns several rows into one, when importing or reconciling data from an external source, or when a rake task or script writes a file other code reads. Covers duplicate hash keys, batch iteration that drops the order you asked for, nil lookups that mean "my query didn't match" rather than "it isn't there", derived files with no generator, an import that rewrites every row though nothing changed, stand-in values such as -1 in an average, and a slow `pluck` over hundreds of thousands of rows.
---

# Lookups and grouping: when the wrong answer doesn't raise

Every item here is a **many-to-one reduction the call site doesn't mention**.
The code asks for one thing, several qualify, one comes back, nothing indicates
a choice was made.

The API for "collapse these" is identical to the API for "there was only one,"
so care at the keyboard doesn't prevent it. An assertion at the point of
reduction does.

## 1. Keying a hash assumes the key is unique

`to_h`, `index_by`, `Hash[]`, and `each_with_object` all resolve duplicate keys
by **last one wins**. No warning, including under `ruby -w`:

```ruby
rows = [ { "store" => "300", "area" => 160_000 },
         { "store" => "300", "area" => 3_759 } ]

rows.index_by { |r| r["store"] }["300"]["area"]   # => 3759
```

Which row survives depends on input order — file order, or whatever the
database returned without an `ORDER BY`.

If the key should be unique, write the line that fails when it stops being:

```ruby
raise "store is not unique in #{path}" if rows.size != rows.map { |r| r["store"] }.uniq.size

by_store = rows.index_by { |r| r["store"] }
```

If it isn't unique, group and choose on purpose. `max_by`, `min_by`, and "the
row with the latest date" are different answers to the same question, so name
which one you meant and why:

```ruby
by_store = rows.group_by { |r| r["store"] }
# Largest wins: a store's rows repeat its details over time, and its floor
# area only grows as the store is extended.
area = by_store.transform_values { |rs| rs.map { |r| r["area"].to_f }.max }
```

"The largest value ever recorded" and "the current value" are not the same
question. Picking the wrong one yields findings that all look real and are
mostly stale.

## 2. A nil lookup is a claim about your query

`find_by` returning nil means *no row matched the query I wrote* — a statement
about the query as much as the data. Before reporting something as missing,
confirm the same call finds a record you know exists. A lookup broken for
everything looks exactly like an empty result.

## 3. Rows repeating an entity are not a table of that entity

An export usually copies an entity's descriptive fields onto every row that
mentions it, and those fields change over the entity's history. Ask **what
varies within a key** before treating the key as an entity; if the answer is
"the fields I'm about to read," §1 applies.

## 4. A file other code reads is an artifact, not scratch

Keep the generator in the repo beside its output, and have it stamp its source
and fetch time into the file.

**"There's no generator" is usually solvable, not permanent.** A derived file's
schema tends to name its own source — four fields matching four columns of a
known dataset is a query you can reconstruct, re-run, and diff against the
file. Do that before concluding the file can't be checked.

Two corollaries: a workaround in one consumer doesn't protect the next one, so
record the reason rather than only the fix; and archive generously when the
extra cost is bytes, because a local copy validates only the columns it kept.

## 5. Re-run the check that found the problem, against the fix

A replacement built from a better source is not verified by having been built
from a better source. Re-running the original failing check is what catches the
new source having its own, different gap.

Related: before computing over a set, say what set it is. "Every record the
provider publishes" and "every record in the one feed I downloaded" can differ
by a handful out of thousands — small enough to miss, large enough to change a
conclusion.

## 6. Batching drops the order you asked for

`relation.order(:fetched_at).find_each` walks the rows in primary-key order,
not `fetched_at` order. `find_each`, `find_in_batches` and `in_batches` batch on
their `cursor:` (the primary key by default) and ignore the scope's order,
logging only "Scoped order is ignored, use :cursor with :order to configure
custom order." (activerecord 8.1.4.1, `relation/batches.rb`, checked
2026-11-22). Code that needs "oldest first, so the latest values win" gets a
different winner and no error.

- For a few thousand rows, use `.order(...).each`.
- For more, batch on the ordered column itself:
  `find_each(cursor: [:fetched_at, :id])`, with `id` after it so the cursor is
  unique.
- `config.active_record.error_on_ignored_order = true` turns the log line into
  an `ArgumentError`, in every environment it is set for.

## 7. A column left out of `select` always saves

Rails skips the UPDATE when you assign a value a record already has. It can't do
that for a column the query didn't fetch: it doesn't know the old value, so it
treats any assignment as a change.

```ruby
# Writes every row on every run, even when nothing changed, and moves updated_at
plants = Plant.select(:id, :code).index_by(&:code)
rows.each { |row| plants[row[:code]]&.update!(flow: row[:flow]) }
```

Nothing raises and the data ends up right, so it shows only as a slow import, or
as a cache keyed on `maximum(:updated_at)` that keeps being thrown away. Include
every column you are about to assign in the `select`. The spec that catches it:
import the same file twice and check that `updated_at` didn't move. (Checked on
Rails 8.1.4.1, 2026-12-16.)

## 8. Stand-in values get into averages

A source often writes a number that means "no value": `-1`, `0`, `999`. An
average, median or count takes it as data. On one site a median came out at 21%
instead of 30% because it included the `-1`s that meant "not reported".

- Before averaging a column, look at its smallest, largest and most common
  values, and leave out the ones that mean "no value".
- Test for the stand-in itself. `< 1` counts the real values below 1 along with
  the `-1`s.
- When a figure goes into a document, put the query or its exact definition
  beside it, and run it again before committing.

## Reading hundreds of thousands of rows: `select_rows`

This one is about speed, not a wrong answer. `pluck` runs its result through
Active Record's type casting, which costs about one extra Ruby object per value.
For a few hundred rows that doesn't matter. For hundreds of thousands,
`connection.select_rows` returns the same arrays in about half the time:

```ruby
rows = ActiveRecord::Base.connection.select_rows("SELECT id, population FROM towns WHERE population > 0")
```

Reading two integer columns of 240,000 rows took 111 ms with `pluck` and 56 ms
with `select_rows`, with half the objects allocated (medians of 9 runs, Rails
8.1.4.1, Postgres 18, 2026-12-16).

`select_rows` returns what the Postgres adapter decodes, not what the model's
attribute types would. Integers, numerics, floats, booleans and timestamps come
back as Ruby values; a `date`, `jsonb` or array column comes back as a string.
Encrypted and serialized attributes need `pluck`.

Use it only when the read is large (100,000 rows or more), runs often (a request
or a frequent job), and the time matters there.
