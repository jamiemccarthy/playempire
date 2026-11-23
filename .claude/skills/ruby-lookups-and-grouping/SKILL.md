---
name: ruby-lookups-and-grouping
description: Building a hash keyed on a field, looking a record up by an id, or reducing many rows to one value — and getting a plausible wrong answer instead of an error. Load when writing `to_h`, `index_by`, `Hash[]`, `group_by`, `find_by`, `find_each` over an ordered relation, or any code that turns several rows into one, when importing or reconciling data from an external source, or when a rake task or script writes a file other code reads. Covers duplicate hash keys, batch iteration that drops the order you asked for, nil lookups that mean "my query didn't match" rather than "it isn't there", and derived files with no generator.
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
rows = [ { "site" => "300", "pop" => 1_600_000 },
         { "site" => "300", "pop" => 3_759 } ]

rows.index_by { |r| r["site"] }["300"]["pop"]   # => 3759
```

Which row survives depends on input order — file order, or whatever the
database returned without an `ORDER BY`.

If the key should be unique, write the line that fails when it stops being:

```ruby
raise "site is not unique in #{path}" if rows.size != rows.map { |r| r["site"] }.uniq.size

by_site = rows.index_by { |r| r["site"] }
```

If it isn't unique, group and choose on purpose. `max_by`, `min_by`, and "the
row with the latest date" are different answers to the same question, so name
which one you meant and why:

```ruby
by_site = rows.group_by { |r| r["site"] }
# Largest wins: a site's rows repeat its metadata over time, and the figure
# gets revised upward as coverage is surveyed.
population = by_site.transform_values { |rs| rs.map { |r| r["pop"].to_f }.max }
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
