# Which gem when — a shortlist for needs this app hasn't had yet

Nothing here is in the Gemfile, and nothing here should be added speculatively.
This is a lookup table for the moment a real need appears, so the choice starts
from a vetted shortlist instead of from whatever a search turns up first.

**These are candidates to evaluate, not endorsements.** Check the release
history before installing — a gem that was the obvious pick a few years ago may
be unmaintained now, or may have been superseded by something in Rails itself.
That check has already changed the answer twice on this project.

Then apply CLAUDE.md's bar: is it in Rails core, can 50 lines do it, is it
maintained and light on dependencies.

## Rails already does this — don't add a gem

The most common mistake is reaching for a gem that a recent Rails absorbed.
All of these are confirmed present in Rails 8.1.

| When you need | Use |
|---|---|
| Recurring / cron-style jobs | Solid Queue's `config/recurring.yml` |
| A side effect that must not fire if the transaction rolls back | `ActiveRecord.after_all_transactions_commit { }` |
| A job or email enqueued inside a transaction to wait for the commit | Already on — `config/initializers/active_job.rb` |
| A hard failure on a lazily-loaded association | `strict_loading` — see `gems.md` § N+1 detection |
| Rate limiting one controller action | `rate_limit to:, within:` (rack-attack stays for edge-level limits) |
| Encrypted database columns | Active Record Encryption (`encrypts :ssn`) |
| Cleaning up an attribute before validation | `normalizes :email, with: ->(e) { e.strip.downcase }` |
| Signed, expiring tokens for a record (password reset, unsubscribe) | `generates_token_for` / `has_secure_token` |
| Inserting or updating thousands of rows | `insert_all` / `upsert_all` |
| Running an expensive query alongside others | `load_async` |
| A liveness endpoint for uptime monitoring | `/up` — already routed |

## Data and Active Record

| When you need | Candidate |
|---|---|
| Soft deletion | `discard` — explicitly **not** `paranoia`, which builds on `default_scope` and surprises you everywhere |
| Full-text search | `pg_search` — Postgres-native, no Elasticsearch to run |
| Database views managed as migrations | `scenic`; `fx` if you also need triggers |
| Typed accessors over a JSONB column | `store_attribute` (casting on a store) or `store_model` (a whole model in JSON) |
| Grouping rows by day/week/month for a chart | `groupdate` |
| Iterating a result set too large to hold at all | `find_each` first; `postgresql_cursor` if that isn't enough |
| Holding tens of thousands of rows resident, as cheaply as possible | No gem — `pluck` into a `Struct`; see below |
| Backfilling data as a versioned, repeatable step | `data_migrate` |

**Holding many rows in memory: `pluck` into a `Struct`, don't `.to_a`.** An
ActiveRecord object costs roughly 3 KB whatever its columns; the same row
plucked and wrapped in a `Struct` costs roughly 350 bytes. Measured 2026-08-28
on 54,281 rows, resident memory after `GC.start`: 168 MB as model objects,
18.2 MB as plucked arrays, 18.4 MB wrapped in a `Struct`.

Two things in those numbers decide when to reach for this. The ActiveRecord
cost barely moves with column count — a three-column model measured ~3,138
bytes a row against a seven-column one's ~3,245 — because the cost is the
object's own machinery (attribute set, type casting, dirty tracking, the
association cache), not the data. So "it's only a few columns" is not a
defence. And the `Struct` wrapper is free, 0.2 MB across all 54,281 rows, so
the readable form is also the cheap one; there is no reason to work with bare
positional arrays and lose the names.

```ruby
Row  = Struct.new(:id, :starts_on, :value)
rows = Model.where(...).pluck(:id, :starts_on, :value).map { |r| Row.new(*r) }
```

A `Struct` answers the same readers the model did, so consumers written against
the model usually need no change.

Below a few thousand rows this is noise. Above about ten thousand — a preloaded
lookup table, an in-memory index for a batch job, anything a long-running job
holds for its whole run — it is the difference between 30 MB and 250 MB.

**Under `fork` it matters twice.** Forked workers share the parent's heap
copy-on-write, but Ruby's garbage collector writes to object headers while
marking, so the pages get copied anyway over a long run: a 250 MB preload
becomes 250 MB per worker in practice. On the 2 GB VM this app deploys to,
already running Puma with Solid Queue in-process, that is an out-of-memory kill
that takes the site down rather than just the job — see the `deploy-and-verify`
skill's `references/troubleshooting.md` § "VM out-of-memory" for what that looks like afterwards.

This is a different problem from iterating a result set too large to hold at
all, which is the row above. This one is about a set you *do* want resident,
held as cheaply as possible.

## Application concerns

| When you need | Candidate |
|---|---|
| Authorization rules — who may do what | `action_policy` |
| Payments and subscriptions | `pay` (Stripe and others) |
| Retrying a flaky external call | `retriable`; add `stoplight` only if it needs a circuit breaker |
| Short, unguessable public IDs | `nanoid` |
| Component-based views with their own tests | `view_component`, plus `lookbook` to browse them |
| CSS in HTML emails that survives Gmail and Outlook | `roadie-rails` — **not** `premailer-rails`; see below |

**Email CSS inlining: `roadie-rails`, not `premailer-rails`.** Mail clients
strip `<style>` blocks, so the styles have to be rewritten onto each element's
`style` attribute. Both gems do that as a delivery-time hook, and
`premailer-rails` is the one blog posts name — it has roughly thirty times the
downloads. It also hasn't had a release since November 2022. `roadie` and
`roadie-rails` are both current. Take the smaller, maintained one.

Three things worth knowing before you commit to it, all verified on
roadie-rails 3.4.0 against this stack:

- It's a per-mailer `include Roadie::Rails::Automatic`, not a global delivery
  hook the way premailer is. Put it in `ApplicationMailer`; a mailer that
  inherits `ActionMailer::Base` directly won't be covered.
- Absolute URLs come from `config.roadie.url_options`, which is a separate
  setting from `action_mailer.default_url_options` — setting the latter does
  nothing. Left unset, relative `href`s stay relative and silently become dead
  links in a mail client.
- It declares `railties < 8.2`, so a Rails 8.2 upgrade will wait on a new
  roadie-rails release. Check that bound before planning one.

## AI and LLM clients

The Gemfile ships none of these. The base repo used to pin `langchainrb` +
`ruby-anthropic`, and that turned out to be a bet placed before the ecosystem
settled — both are dormant, so the choice is now the project's.

**Check the gem name, not the repo name.** The official SDKs are published under
short names that don't match their GitHub repos, and at least one plausible
guess lands on an abandoned gem.

| When you need | Gem | Repo |
|---|---|---|
| One API across several providers, or the freedom to switch later | `ruby_llm` | `crmne/ruby_llm` |
| Claude, committed | `anthropic` | `anthropics/anthropic-sdk-ruby` |
| OpenAI, committed | `openai` | `openai/openai-ruby` |

`openai-ruby` **is a real gem on RubyGems and is not the SDK** — it's an
unrelated 0.1.0 from 2016. `anthropic-sdk-ruby` isn't a gem name at all.

**Choosing between them.** The official SDKs are generated from each provider's
API spec and release within days of a new API feature, so they're the shortest
path to anything new and the natural pick for a project that has settled on one
provider. `ruby_llm` puts one interface over many providers and adds
Rails-shaped conveniences; it's worth it when you're comparing models, need a
fallback provider, or genuinely don't know yet. It necessarily trails the
official SDKs on brand-new provider-specific features.

Either way, keep the call sites behind a thin app-level wrapper. That's what
makes the Cloudflare AI Gateway headers a one-file concern, and it's what makes
this decision reversible.

**Don't reach for `langchainrb`.** Last release 0.19.5, May 2025, still
pre-1.0. Its RAG and agent abstractions are the reason people pick it, but on a
Rails app that usually amounts to a retrieval query plus a prompt, both of which
are short to write directly. `langchainrb_rails` is a separate gem and also
dormant.

**Two related gems, if the feature needs them:**

- `neighbor` — pgvector similarity search in Active Record. Provides the
  `nearest_neighbors` scope, and you need it explicitly. It is not pulled in by
  anything else.
- `tiktoken_ruby` — OpenAI's tokenizer. Correct for OpenAI models and *wrong for
  Claude*, which uses a different tokenizer and exposes a token-counting
  endpoint on the API instead.

## Outgrowing the Postgres-only setup

The Solid trio (Queue, Cache, Cable) on a single Postgres is the **launch**
choice, not a permanent constraint. It's the right default — one datastore to
run, back up, and pay for — but each piece has a ceiling, and a project that
hits one should move rather than contort around it.

| Symptom | Candidate |
|---|---|
| Job throughput limited by Solid Queue's polling, or you need its maturity around retries and unique jobs | `sidekiq` (Redis) or `good_job` (stays on Postgres, uses `LISTEN/NOTIFY`) |
| More concurrent WebSocket connections than Solid Cable comfortably carries | `anycable-rails` |
| Action Cable metrics that need percentiles or histograms, beyond what log fields give you | `yabeda` + `yabeda-prometheus` (needs Prometheus and Grafana; see `rails-turbo/references/cable-monitoring.md` for the no-new-service version first) |
| A lock held across processes or machines | `redlock` (Redis), or Postgres advisory locks via `with_advisory_lock` first |
| Cache traffic loud enough to hurt the primary database | Redis or Memcached behind `ActiveSupport::Cache` |

`good_job` is worth a look before Redis specifically because it keeps the
one-datastore property while removing the polling — the main thing Solid Queue
gives up.

Adding Redis is an infrastructure decision, not just a gem: another service to
run in Kamal, another thing that can be down, another credential. Write it up
in `docs/PROJECT_ADR.md`.

## Development and testing

| When you need | Candidate |
|---|---|
| To catch HTTP calls and other non-database side effects inside a transaction | `isolator` |
| To stop a fixed N+1 from coming back | `n_plus_one_control` |
| To test a concern without inventing a real model | `with_model` |
| Recorded HTTP fixtures beyond what WebMock stubs cover | `vcr` — see `rails-testing` § external APIs first |
| Realistic local data without copying production personal data | `evil-seed` |
| Per-request query and timing breakdown in the browser | `rack-mini-profiler` |
| Memory and boot-time benchmarking | `derailed_benchmarks` |
| Lint rules for spec files | `rubocop-rspec` — see the note below before adding |

**`rubocop-rspec` needs one extra step.** It doesn't conflict with
`rubocop-rails-omakase` — omakase defines no `RSpec/*` cops and doesn't
disable that department, so the two never argue about the same rule. But
omakase's approach is to switch ten whole departments off and re-enable about
fifty specific cops, while rubocop-rspec arrives with its full department
enabled at its own defaults. Dropping it in unmodified roughly triples the
active rule count, which is against the spirit of the house style rather than
against the config. Turn the department off and opt in:

```yaml
# .rubocop.yml
RSpec:
  Enabled: false
RSpec/Focus:          # the one that catches a committed `fit`/`fdescribe`
  Enabled: true
```

## Deliberately excluded

Not oversights — these conflict with the stack or the philosophy, and adding
one pulls a lot behind it:

- **The `dry-*` suite** — a parallel set of conventions to Rails' own, and a
  large one. Against "mostly use Rails defaults."
- **Inertia, GraphQL, and the React/TypeScript toolchain** (`inertia_rails`,
  `graphql`, `typelizer`, `js-routes`, `vite_rails`) — server-rendered Hotwire
  is the choice here. Adopting these is a rewrite, not an addition.
- **`devise`** — auth is hand-rolled; see the `rails-authentication` skill.
- **`standard`** — a complete style configuration, same job as
  `rubocop-rails-omakase`. Pick one; omakase is the house style here.
  (`rubocop-rspec` is *not* in this category — see above.)

If one of these becomes genuinely necessary, that's a decision worth writing
down in `docs/PROJECT_ADR.md`, not a quiet `bundle add`.
